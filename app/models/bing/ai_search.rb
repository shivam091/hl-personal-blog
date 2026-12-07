# encoding: UTF-8

module Bing
  # Copilot's and Bing's AI answers beside Bing search: a page cited often
  # but rarely clicked is one AI answers use without sending readers, and a
  # grounding query the blog doesn't rank for is a search to write for.
  class AiSearch
    ASSISTANT = "Copilot"

    Cited = Struct.new(:label, :page_path, :citations, :clicks, :impressions, :visits, keyword_init: true)
    Grounding = Struct.new(:label, :citations, :citation_share, :clicks, :impressions, :position, keyword_init: true)

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?
      AiDay.exists? || AiCitation.exists?
    end

    # Nil on days not uploaded, so a gap isn't drawn as no citations.
    def daily_citations(within = period)
      days = AiDay.where(date: within.from..within.to).only(:date, :citations).index_by(&:date)
      (within.from..within.to).map { |date| days[date]&.citations }
    end

    # Nil with no day uploaded, rather than read as none.
    def citations(within = period)
      days = AiDay.where(date: within.from..within.to)
      days.sum(:citations) if days.exists?
    end

    def copilot_visits(within = period)
      copilot_sessions(within).size
    end

    # The upload of cited pages or grounding queries that overlaps the period
    # most, since Bing gives them as totals over the span picked on export.
    def pages_span
      @pages_span ||= closest_span("pages")
    end

    def queries_span
      @queries_span ||= closest_span("queries")
    end

    # Nil without a pages upload, so a page Bing's AI never cited reads as
    # none only when there's an upload that would have named it.
    def page_citations(page_path)
      return unless pages_span

      AiCitation.where(kind: "pages", from: pages_span.from, to: pages_span.to, page_path: page_path).sum(:citations)
    end

    # Bing's clicks over the upload's own span, so the two count the same days.
    def cited_pages(limit: 10)
      return [] unless pages_span

      within = span_period(pages_span)
      clicks = Stat.grouped(within.apply(Stat.pages), by: [:page_path]).index_by { |row| row[:page_path] }
      visits = copilot_sessions(within).group_by(&:landing_path).transform_values(&:size)
      AiCitation.where(kind: "pages", from: pages_span.from, to: pages_span.to).order(citations: :desc, label: :asc).limit(limit).map do |citation|
        found = clicks[citation.page_path]
        Cited.new(label: citation.label, page_path: citation.page_path, citations: citation.citations,
          clicks: found&.clicks || 0, impressions: found&.impressions || 0, visits: visits.fetch(citation.page_path, 0))
      end
    end

    def grounding_queries(limit: 10)
      return [] unless queries_span

      within = span_period(queries_span)
      ranked = Stat.grouped(within.apply(Stat.queries), by: [:query]).index_by { |row| row[:query].to_s.downcase.squish }
      AiCitation.where(kind: "queries", from: queries_span.from, to: queries_span.to).order(citations: :desc, label: :asc).limit(limit).map do |citation|
        found = ranked[citation.label.to_s.downcase.squish]
        Grounding.new(label: citation.label, citations: citation.citations, citation_share: citation.citation_share,
          clicks: found&.clicks || 0, impressions: found&.impressions || 0, position: found&.position)
      end
    end

    private

    # Overlapping the period by the most days, the newest on a tie, and
    # otherwise the newest of all, so an upload a little off the period's
    # dates is still read.
    def closest_span(kind)
      spans = AiCitation.ranges(kind)
      overlap = ->(span) { [[span.to, period.to].min - [span.from, period.from].max + 1, 0].max.to_i }
      spans.max_by { |span| [overlap.(span), span.to, span.from] }
    end

    def span_period(span)
      Period.new({from: span.from.iso8601, to: span.to.iso8601})
    end

    def copilot_sessions(within)
      @copilot_sessions ||= {}
      @copilot_sessions[within.key] ||= Mixpanel::Session.human.where(date: within.from..within.to)
        .only(:date, :referring_domain, :utm, :landing_path)
        .select { |session| Mixpanel::AiAssistants.of(session) == ASSISTANT }
    end
  end
end
