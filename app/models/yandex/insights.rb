# encoding: UTF-8

module Yandex
  # Read as Search Console's and Bing's are, so the same cards say the same
  # thing about every engine.
  class Insights
    include EngineInsights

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

    attr_reader :country

    def initialize(period, country: nil)
      super(period)
      @country = country
    end

    # Yandex has to be asked for each country by name, so one it isn't asked
    # about has figures nobody knows rather than none.
    def splits?(picked)
      !picked.is_a?(String) || PerformanceSyncService::COUNTRIES.key?(picked)
    end

    def totals(within = period)
      @totals ||= {}
      @totals[within.key] ||= Stat.grouped(totals_criteria(within), by: []).totals
    end

    # The site's days reach further back than the queries previous_synced?
    # goes by, so the totals can be compared sooner than the rest.
    def previous_totals
      synced = if period.compare_countries?
        previous_synced?
      else
        reaches_back?(country ? Stat.countries : Stat.site_totals)
      end
      totals(period.previous) if synced
    end

    # A country has no row for a day it had nothing on, which would otherwise
    # read as a day not synced.
    def daily(field, within = period)
      return super unless picked(within)

      @country_days ||= {}
      rows = @country_days[within.key] ||= begin
        grouped = Stat.grouped(totals_criteria(within), by: [:date])
        days_synced(Stat.countries, within).index_with { grouped.zero }
          .merge(grouped.index_by(&:date))
      end
      (within.from..within.to).map { |date| rows[date]&.value(field) }
    end

    def query_page_rows(queries)
      Stat.grouped(period.apply(Stat.query_pages.where(:query.in => queries)), by: [:query, :page_path]).to_a
    end

    # Split by country only by page, as Search Console's are, so a country's
    # clicks are its pages' added up.
    def countries(within = period)
      Stat.grouped(within.apply(Stat.countries), by: [:country]).index_by do |row|
        row[:country]
      end
    end

    # None before Yandex's first days by country, or every one would read as new.
    def previous_countries
      countries(period.previous) if compares?(Stat.countries)
    end

    def devices(within = period)
      Stat.grouped(within.apply(Stat.devices), by: [:device]).index_by do |row|
        row[:device]
      end
    end

    def previous_devices
      devices(period.previous) if compares?(Stat.devices)
    end

    def pages_by_country
      Stat.grouped(period.apply(Stat.countries), by: [:page_path, :country]).index_by do |row|
        [row[:page_path], row[:country]]
      end
    end

    def page_daily(path, within = period)
      rows = Stat.grouped(within.apply(Stat.pages.where(page_path: path)), by: [:date])
      page_series(rows, (within.from..within.to).to_a, days_synced(Stat.pages, within))
    end

    # By impressions, since most queries Yandex shows a page for never bring a
    # click to order them by.
    def page_queries(path, within = period, limit: 10)
      Stat.grouped(within.apply(Stat.query_pages.where(page_path: path)), by: [:query])
        .order(impressions: :desc, clicks: :desc, query: :asc).limit(limit).to_a
    end

    # By the pages and queries, since Yandex gives those for two weeks only
    # and everything would read as new against the site's longer history.
    def previous_synced?
      return @previous_synced if defined?(@previous_synced)

      @previous_synced = if period.compare_countries?
        splits?(period.compare_country)
      else
        reaches_back?(Stat.where(:report.in => %w[page query]))
      end
    end

    # Yandex alone says how often a query is searched whether or not the blog
    # was seen, so these are the topics readers want and can't find it for.
    def unmet_demand(limit: 10)
      wanted = queries.select do |row|
        row[:demand].to_i.positive? &&
          row.position &&
          OUT_OF_SIGHT.cover?(row.position)
      end
      wanted.sort_by do |row|
        [-row[:demand], -row.impressions, row[:query].to_s]
      end.first(limit || wanted.size)
    end

    def checked?
      UrlStatus.exists?
    end

    def found_paths
      @found_paths ||= UrlStatus.where(state: "in_search").pluck(:url).to_set do |url|
        IndexCoverage.path_of(url)
      end
    end

    # The day the pages and queries begin, when that's after the period does,
    # so fewer of them than clicks isn't read as figures gone missing.
    def details_start
      return @details_start if defined?(@details_start)

      first = Stat.whole.where(:report.in => %w[page query]).min(:date)&.to_date
      @details_start = (first if first && first > period.from)
    end

    def to_csv(export, engines:, visits:)
      CSV.generate do |csv|
        next if write_csv(csv, export)

        case export
        when "demand"
          csv << ["Query", "Searches on Yandex", "Clicks", "Impressions", "Position"]
          unmet_demand(limit: nil).each do |row|
            csv << [row[:query], row[:demand], row.clicks, row.impressions, row.position.round(1)]
          end
        when "engines" then write_engines_csv(csv, engines)
        when "visits" then write_visits_csv(csv, visits)
        end
      end
    end

    private

    def stats
      Stat
    end

    def picked(within)
      within.country || country
    end

    # Yandex splits countries only by page, so a country's clicks are its
    # pages' added up.
    def totals_criteria(within)
      code = picked(within)
      criteria = if code
        Stat.countries.where(country: CountryCodes.criterion(code))
      else
        Stat.site_totals
      end
      within.apply(criteria)
    end

    def compares?(stats)
      period.compare? && reaches_back?(stats)
    end

    # The site's days start before its pages' do, and a day nothing was shown
    # on has only the site's row to say it was synced.
    def days_synced(stats, within)
      first = stats.whole.min(:date)&.to_date
      return [] unless first

      [Stat.site_totals, stats].flat_map do |scope|
        within.apply(scope).distinct(:date).map(&:to_date)
      end.uniq.select { |date| date >= first }
    end

    def reaches_back?(stats)
      stats.where(:date.lte => period.previous.from).exists?
    end
  end
end
