# encoding: UTF-8

module Yandex
  # Read as Search Console's and Bing's are, so the same cards say the same
  # thing about every engine.
  class Insights
    include SearchSummary

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?
      Stat.exists?
    end

    def totals(within = period)
      @totals ||= {}
      @totals[within.key] ||= Stat.grouped(within.apply(Stat.site_totals), by: []).totals
    end

    # The site's days reach further back than the queries previous_synced?
    # goes by, so the totals can be compared sooner than the rest.
    def previous_totals
      totals(period.previous) if reaches_back?(Stat.site_totals)
    end

    # Nil on days not synced, so a gap in the import isn't drawn as no clicks.
    def daily(field, within = period)
      @daily_rows ||= {}
      rows = @daily_rows[within.key] ||= Stat.grouped(within.apply(Stat.site_totals), by: [:date]).index_by(&:date)
      (within.from..within.to).map { |date| rows[date]&.value(field) }
    end

    def queries(within = period)
      @queries ||= {}
      @queries[within.key] ||= Stat.grouped(within.apply(Stat.queries), by: [:query]).to_a
    end

    def pages(within = period)
      @pages ||= {}
      @pages[within.key] ||= Stat.grouped(within.apply(Stat.pages), by: [:page_path]).index_by { |row| row[:page_path] }
    end

    # A card has room for only a few.
    def page_queries(path, within = period, limit: 5)
      Stat.grouped(within.apply(Stat.query_pages.where(page_path: path)), by: [:query])
        .order(impressions: :desc, clicks: :desc, query: :asc).limit(limit).to_a
    end

    # By the pages and queries, since Yandex gives those for two weeks only
    # and everything would read as new against the site's longer history.
    def previous_synced?
      return @previous_synced if defined?(@previous_synced)

      @previous_synced = reaches_back?(Stat.where(:report.in => %w[page query]))
    end

    private

    def reaches_back?(stats)
      stats.where(:date.lte => period.previous.from).exists?
    end
  end
end
