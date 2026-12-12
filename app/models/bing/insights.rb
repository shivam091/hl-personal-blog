# encoding: UTF-8

module Bing
  # Bing's figures read as Search Console's are on Google insights, so the
  # same cards say the same thing about either engine. Clicks and impressions
  # come from the site's daily totals; queries and pages, and so position,
  # from the weekly reports, as Bing gives the site's days no position.
  class Insights
    include SearchSummary

    NAME = "Bing"
    # Bing's API gives no indexing verdict, so a crawl is the nearest step.
    FOUND_STEP = "Crawled"

    EXPORTS = {
      "queries" => "Queries",
      "opportunities" => "Opportunities",
      "new" => "New queries",
      "lost" => "Lost queries",
      "pages" => "Low-CTR pages",
      "ctr" => "CTR by position",
      "engines" => "Bing and Google, page by page",
      "visits" => "Bing clicks and visits from Bing",
      "cited" => "Pages cited in AI answers",
      "grounding" => "Grounding queries"
    }.freeze

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?
      Stat.exists?
    end

    # Position from the queries, as the only figures that carry one.
    def totals(within = period)
      @totals ||= {}
      @totals[within.key] ||= Stat.grouped(within.apply(Stat.site_totals), by: []).totals
        .merge(position: Stat.grouped(within.apply(Stat.queries), by: []).totals.position)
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
      QueryPageStat.grouped(period.apply(QueryPageStat.where(:query.in => queries)), by: [:query, :page_path]).to_a
    end

    # So a query with no page is one Bing didn't say, not one nothing ranks for.
    def names_every_ranking_page?
      false
    end

    # Bing pairs pages with queries only for its top ones, so most pages have
    # none, and a card has room for only a few.
    def page_queries(path, within = period, limit: 5)
      QueryPageStat.grouped(within.apply(QueryPageStat.where(page_path: path)), by: [:query])
        .order(impressions: :desc, clicks: :desc, query: :asc).limit(limit).to_a
    end

    def previous_synced?
      return @previous_synced if defined?(@previous_synced)

      @previous_synced = Stat.where(:date.lte => period.previous.from).exists?
    end

    # Pages and queries come a week at a time, so a period shorter than a
    # week can hold none of them while the site's days are all there.
    def weekly_gap?
      period.apply(Stat.site_totals).exists? && !period.apply(Stat.queries).exists?
    end

    # When Bing last came to each page it was asked about; one it never came
    # to gets its own bucket rather than counting as old.
    def crawl_ages(today: Date.current)
      ages = url_infos.map { |info| info.last_crawled_at && (today - info.last_crawled_at.to_date).to_i }
      IndexCoverage::CRAWL_BUCKETS.transform_values { |range| ages.count { |days| days && range.cover?(days) } }
        .merge(IndexCoverage::NEVER_CRAWLED => ages.count(&:nil?))
    end

    def checked?
      url_infos.any?
    end

    def found_paths
      @found_paths ||= UrlInfo.where(UrlInfo::STATES.fetch("crawled").last).pluck(:url).to_set { |url| IndexCoverage.path_of(url) }
    end

    # Changed since Bing last crawled them, so its results still show the
    # old page; most read first, since that's where the old copy costs most.
    def changed_since_crawl(views = {})
      url_infos.filter_map do |info|
        page = info.sitemap_page
        next unless page&.last_modified_at && info.last_crawled_at && page.last_modified_at > info.last_crawled_at

        IndexCoverage::Stale.new(page: page, crawled_at: info.last_crawled_at, changed_at: page.last_modified_at)
      end.sort_by { |row| [-views.fetch(IndexCoverage.path_of(row.page.url), 0), row.crawled_at, row.page.url] }
    end

    def to_csv(export, engines:, visits:, ai:)
      CSV.generate do |csv|
        next if write_csv(csv, export)

        case export
        when "engines"
          csv << ["Page", "Bing clicks", "Google clicks", "Bing share of clicks", "Bing impressions", "Google impressions", "Bing position", "Google position"]
          engines.pages(limit: nil).each do |row|
            csv << [row.key, row.engine_clicks, row.google_clicks, row.engine_share&.round(4), row.engine_impressions, row.google_impressions,
              row.engine_position&.round(1), row.google_position&.round(1)]
          end
        when "visits"
          csv << ["Date", "Bing clicks", "Visits from Bing"]
          (period.from..period.to).zip(daily(:clicks), visits.daily).each { |date, clicks, sessions| csv << [date.iso8601, clicks, sessions] if period.covers?(date) }
        when "cited"
          csv << ["Page", "Citations", "Citations uploaded", "Bing clicks", "Bing impressions", "Visits from Copilot"]
          ai.cited_pages(limit: nil).each do |row|
            csv << [row.label, row.citations, ai.pages_uploaded_at.to_date.iso8601, row.clicks, row.impressions, row.visits]
          end
        when "grounding"
          csv << ["Grounding query", "Citations", "Citation share", "Citations uploaded", "Bing clicks", "Bing impressions", "Bing position"]
          ai.grounding_queries(limit: nil).each do |row|
            csv << [row.label, row.citations, row.citation_share, ai.queries_uploaded_at.to_date.iso8601, row.clicks, row.impressions,
              row.position&.round(1)]
          end
        end
      end
    end

    private

    def url_infos
      @url_infos ||= UrlInfo.includes(:sitemap_page).only(:last_crawled_at, :sitemap_page_id).to_a
    end
  end
end
