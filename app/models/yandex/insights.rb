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

    def totals(within = period)
      @totals ||= {}
      @totals[within.key] ||= Stat.grouped(within.apply(Stat.site_totals), by: []).totals
    end

    # The site's days reach further back than the queries previous_synced?
    # goes by, so the totals can be compared sooner than the rest.
    def previous_totals
      totals(period.previous) if reaches_back?(Stat.site_totals)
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

    def pages_by_country
      Stat.grouped(period.apply(Stat.countries), by: [:page_path, :country]).index_by do |row|
        [row[:page_path], row[:country]]
      end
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

    def reaches_back?(stats)
      stats.where(:date.lte => period.previous.from).exists?
    end
  end
end
