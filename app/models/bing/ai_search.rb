# encoding: UTF-8

module Bing
  # Copilot's and Bing's AI answers beside Bing search: a page cited often
  # but rarely clicked is one AI answers use without sending readers, and a
  # grounding query the blog doesn't rank for is a search to write for.
  class AiSearch
    ASSISTANT = "Copilot"

    Cited = Struct.new(
      :label,
      :page_path,
      :citations,
      :clicks,
      :impressions,
      :visits,
      keyword_init: true
    )
    Grounding = Struct.new(
      :label,
      :citations,
      :citation_share,
      :clicks,
      :impressions,
      :position,
      keyword_init: true
    )

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?
      AiDay.exists? || AiCitation.exists?
    end

    # Nil on days not uploaded, so a gap isn't drawn as no citations.
    def daily_citations(within = period)
      days = within.apply(AiDay).only(:date, :citations).index_by(&:date)
      (within.from..within.to).map { |date| days[date]&.citations }
    end

    # Nil with no day uploaded, rather than read as none.
    def citations(within = period)
      days = within.apply(AiDay)
      days.sum(:citations) if days.exists?
    end

    def copilot_visits(within = period)
      copilot_sessions(within).size
    end

    # Only the latest export is read, since Bing writes no dates into it.
    def pages_uploaded_at
      return @pages_uploaded_at if defined?(@pages_uploaded_at)

      @pages_uploaded_at = AiCitation.latest_upload("pages")
    end

    def queries_uploaded_at
      return @queries_uploaded_at if defined?(@queries_uploaded_at)

      @queries_uploaded_at = AiCitation.latest_upload("queries")
    end

    # Nil without a pages upload, so a page Bing's AI never cited reads as
    # none only when there's an upload that would have named it.
    def page_citations(page_path)
      return unless pages_uploaded_at

      AiCitation.latest("pages").where(page_path: page_path).sum(:citations)
    end

    def citations_by_page
      @citations_by_page ||= AiCitation.latest("pages").pluck(:page_path, :citations)
        .each_with_object(Hash.new(0)) do |(path, citations), paths|
          paths[path] += citations if path
        end
    end

    # The export's range is unknown, so clicks and visits are the period's;
    # the two count different days, which the cards say.
    def cited_pages(limit: 10)
      return [] unless pages_uploaded_at

      clicks = Stat.grouped(period.apply(Stat.pages), by: [:page_path]).index_by do |row|
        row[:page_path]
      end
      visits = copilot_sessions(period).group_by(&:landing_path).transform_values(&:size)
      AiCitation.latest("pages").order(citations: :desc, label: :asc).limit(limit).map do |citation|
        found = clicks[citation.page_path]
        Cited.new(
          label: citation.label,
          page_path: citation.page_path,
          citations: citation.citations,
          clicks: found&.clicks || 0,
          impressions: found&.impressions || 0,
          visits: visits.fetch(citation.page_path, 0)
        )
      end
    end

    def grounding_queries(limit: 10)
      return [] unless queries_uploaded_at

      ranked = Stat.grouped(period.apply(Stat.queries), by: [:query]).index_by do |row|
        row[:query].to_s.downcase.squish
      end
      AiCitation.latest("queries").order(citations: :desc, label: :asc).limit(limit).map do |citation|
        found = ranked[citation.label.to_s.downcase.squish]
        Grounding.new(
          label: citation.label,
          citations: citation.citations,
          citation_share: citation.citation_share,
          clicks: found&.clicks || 0,
          impressions: found&.impressions || 0,
          position: found&.position
        )
      end
    end

    private

    def copilot_sessions(within)
      @copilot_sessions ||= {}
      @copilot_sessions[within.key] ||= within.apply(Mixpanel::Session.human)
        .only(:date, :referring_domain, :utm, :landing_path)
        .select { |session| Mixpanel::AiAssistants.of(session) == ASSISTANT }
    end
  end
end
