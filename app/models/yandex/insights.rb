# encoding: UTF-8

module Yandex
  # Read as Search Console's and Bing's are, so the same cards say the same
  # thing about every engine.
  class Insights
    include SearchSummary

    NAME = "Yandex"
    FOUND_STEP = "In search"

    # Past the first page, where being searched for often brings no readers.
    OUT_OF_SIGHT = (10.5..)
    EXPORTS = {
      "queries" => "Queries",
      "opportunities" => "Opportunities",
      "demand" => "Searched for, ranked low",
      "new" => "New queries",
      "lost" => "Lost queries",
      "pages" => "Low-CTR pages",
      "ctr" => "CTR by position",
      "engines" => "Yandex and Google, page by page",
      "visits" => "Yandex clicks and visits from Yandex"
    }.freeze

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

    def query_page_rows(queries)
      Stat.grouped(period.apply(Stat.query_pages.where(:query.in => queries)), by: [:query, :page_path]).to_a
    end

    # Split by country only by page, as Search Console's are, so a country's
    # clicks are its pages' added up.
    def countries(within = period)
      Stat.grouped(within.apply(Stat.countries), by: [:country]).index_by { |row| row[:country] }
    end

    def pages_by_country
      Stat.grouped(period.apply(Stat.countries), by: [:page_path, :country]).index_by { |row| [row[:page_path], row[:country]] }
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

    # Yandex alone says how often a query is searched whether or not the blog
    # was seen, so these are the topics readers want and can't find it for.
    def unmet_demand(limit: 10)
      wanted = queries.select { |row| row[:demand].to_i.positive? && row.position && OUT_OF_SIGHT.cover?(row.position) }
      wanted.sort_by { |row| [-row[:demand], -row.impressions, row[:query].to_s] }.first(limit || wanted.size)
    end

    def checked?
      UrlStatus.exists?
    end

    def found_paths
      @found_paths ||= UrlStatus.where(state: "in_search").pluck(:url).to_set { |url| IndexCoverage.path_of(url) }
    end

    # The day the pages and queries begin, when that's after the period does,
    # so fewer of them than clicks isn't read as figures gone missing.
    def details_start
      return @details_start if defined?(@details_start)

      first = Stat.where(:report.in => %w[page query]).min(:date)&.to_date
      @details_start = (first if first && first > period.from)
    end

    def to_csv(export, engines:, visits:)
      CSV.generate do |csv|
        next if write_csv(csv, export)

        case export
        when "demand"
          csv << ["Query", "Searches on Yandex", "Clicks", "Impressions", "Position"]
          unmet_demand(limit: nil).each { |row| csv << [row[:query], row[:demand], row.clicks, row.impressions, row.position.round(1)] }
        when "engines"
          csv << ["Page", "Yandex clicks", "Google clicks", "Yandex share of clicks", "Yandex impressions", "Google impressions", "Yandex position", "Google position"]
          engines.pages(limit: nil).each do |row|
            csv << [row.key, row.engine_clicks, row.google_clicks, row.engine_share&.round(4), row.engine_impressions, row.google_impressions,
              row.engine_position&.round(1), row.google_position&.round(1)]
          end
        when "visits"
          csv << ["Date", "Yandex clicks", "Visits from Yandex"]
          (period.from..period.to).zip(daily(:clicks), visits.daily).each { |date, clicks, sessions| csv << [date.iso8601, clicks, sessions] if period.covers?(date) }
        end
      end
    end

    private

    def reaches_back?(stats)
      stats.where(:date.lte => period.previous.from).exists?
    end
  end
end
