# encoding: UTF-8

module Bing
  # Bing beside Google over the same days, page by page and query by query,
  # so where one engine ranks the blog better than the other shows. Google's
  # every search type, as Bing's totals cover web, chat, news and images too.
  class EngineComparison
    # A position on fewer impressions than this is mostly noise.
    MIN_IMPRESSIONS = 10
    # An average position moves a place or two from week to week, so a smaller
    # gap says nothing about either engine.
    POSITION_GAP = 3

    Row = Struct.new(:key, :bing_clicks, :google_clicks, :bing_impressions, :google_impressions, :bing_position, :google_position,
      keyword_init: true) do
      def clicks
        bing_clicks + google_clicks
      end

      def bing_share
        bing_clicks.fdiv(clicks) if clicks.positive?
      end

      # Positive where Bing ranks it higher, so the sign says which engine
      # is ahead. Only where both saw it often enough to judge.
      def gap
        return unless bing_impressions >= MIN_IMPRESSIONS && google_impressions >= MIN_IMPRESSIONS && bing_position && google_position

        google_position - bing_position
      end

      def leader
        return unless gap&.abs&.>=(POSITION_GAP)

        gap.positive? ? :bing : :google
      end
    end

    attr_reader :period

    def initialize(period, bing:, google:)
      @period = period
      @bing = bing
      @google = google
    end

    def any?
      @bing.any? && @google.any?
    end

    # Both engines synced from before the period compared with, so one that
    # wasn't yet doesn't hand the other every click.
    def compared?
      @bing.compared? && @google.compared?
    end

    def bing_clicks(within = period)
      @bing.totals(within).clicks
    end

    def google_clicks(within = period)
      @google.totals(within).clicks
    end

    def bing_share(within = period)
      total = bing_clicks(within) + google_clicks(within)
      bing_clicks(within).fdiv(total) if total.positive?
    end

    # As a percentage of each bucket's clicks, worked out from the bucket's
    # own sums rather than averaged over its days. A day either engine wasn't
    # synced for is left out of both, so a gap isn't read as one engine
    # taking every click.
    def share(granularity, within = period)
      pairs = @bing.daily(:clicks, within).zip(@google.daily(:clicks, within)).map { |bing, google| bing && google ? [bing, google] : [nil, nil] }
      bing, google = pairs.transpose.map { |values| granularity.sums_for(within, values) }
      bing.zip(google).map { |found, seen| (found.to_f / (found + seen) * 100).round(1) if found && seen && (found + seen).positive? }
    end

    # Most clicked first, since that's where a difference costs most readers.
    def pages(limit: 10)
      joined(@bing.pages.values, @google.pages.values, :page_path, limit)
    end

    # Joined on the words, whatever their case, as the two engines don't
    # always report a query the same way.
    def queries(limit: 10)
      joined(@bing.queries, @google.queries, :query, limit) { |query| query.to_s.downcase.squish }
    end

    # The queries one engine ranks clearly higher than the other, most seen
    # first, so the gap worth closing is the one at the top.
    def leaders(engine, limit: 10)
      queries(limit: nil)
        .select { |row| row.leader == engine }
        .sort_by { |row| [-(row.bing_impressions + row.google_impressions), row.key.to_s] }
        .first(limit)
    end

    private

    def joined(bing_rows, google_rows, key, limit)
      normal = block_given? ? ->(value) { yield value } : :itself.to_proc
      bing = bing_rows.index_by { |row| normal.(row[key]) }
      google = google_rows.index_by { |row| normal.(row[key]) }
      rows = (bing.keys | google.keys).compact.map do |name|
        found, seen = bing[name], google[name]
        Row.new(key: (found || seen)[key], bing_clicks: found&.clicks || 0, google_clicks: seen&.clicks || 0,
          bing_impressions: found&.impressions || 0, google_impressions: seen&.impressions || 0,
          bing_position: found&.position, google_position: seen&.position)
      end
      rows.sort_by { |row| [-row.clicks, -(row.bing_impressions + row.google_impressions), row.key.to_s] }.first(limit || rows.size)
    end
  end
end
