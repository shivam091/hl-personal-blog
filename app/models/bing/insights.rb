# encoding: UTF-8

module Bing
  # Bing's figures read as Search Console's are on Google insights, so the
  # same cards say the same thing about either engine. Clicks and impressions
  # come from the site's daily totals; queries and pages, and so position,
  # from the weekly reports, as Bing gives the site's days no position.
  class Insights
    include EngineInsights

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

    # Position from the queries, as the only figures that carry one.
    def totals(within = period)
      @totals ||= {}
      @totals[within.key] ||= Stat.grouped(within.apply(Stat.site_totals), by: []).totals
        .merge(position: Stat.grouped(within.apply(Stat.queries), by: []).totals.position)
    end

    def query_page_rows(queries)
      QueryPageStat.grouped(period.apply(QueryPageStat.where(:query.in => queries)), by: [:query, :page_path]).to_a
    end

    # So a query with no page is one Bing didn't say, not one nothing ranks for.
    def names_every_ranking_page?(_query = nil)
      false
    end

    # By the week, as Bing gives pages no days. Bing dates a week the day after
    # it ends, which would read as the week to come.
    def page_weekly(path, within = period)
      reported = Stat.reported_weeks(within)
      return {} if reported.empty?

      # So a week missing between two others shows as a gap.
      weeks = ((reported.min..reported.max).step(7).to_a | reported).sort
      rows = Stat.grouped(within.apply(Stat.pages.where(page_path: path)), by: [:date])
      {
        weeks: weeks.map { |date| date - 7 },
        figures: page_series(rows, weeks, reported)
      }
    end

    # By impressions, since most queries Bing shows a page for never bring a
    # click to order them by.
    def page_queries(path, within = period, limit: 10)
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
      period.apply(Stat.site_totals).exists? &&
        !period.apply(Stat.queries).exists?
    end

    # When Bing last came to each page it was asked about; one it never came
    # to gets its own bucket rather than counting as old.
    def crawl_ages(today: Date.current)
      ages = url_infos.map do |info|
        info.last_crawled_at && (today - info.last_crawled_at.to_date).to_i
      end
      IndexCoverage::CRAWL_BUCKETS.transform_values do |range|
        ages.count { |days| days && range.cover?(days) }
      end
        .merge(IndexCoverage::NEVER_CRAWLED => ages.count(&:nil?))
    end

    def checked?
      url_infos.any?
    end

    def found_paths
      @found_paths ||= UrlInfo.where(UrlInfo::STATES.fetch("crawled").last).pluck(:url).to_set do |url|
        IndexCoverage.path_of(url)
      end
    end

    # Changed since Bing last crawled them, so its results still show the
    # old page; most read first, since that's where the old copy costs most.
    def changed_since_crawl(views = {})
      url_infos.filter_map do |info|
        page = info.sitemap_page
        unless page&.last_modified_at &&
          info.last_crawled_at &&
          page.last_modified_at > info.last_crawled_at
          next
        end

        IndexCoverage::Stale.new(
          page: page,
          crawled_at: info.last_crawled_at,
          changed_at: page.last_modified_at
        )
      end.sort_by do |row|
        [-views.fetch(IndexCoverage.path_of(row.page.url), 0), row.crawled_at, row.page.url]
      end
    end

    def to_csv(export, engines:, visits:, ai:)
      CSV.generate do |csv|
        next if write_csv(csv, export)

        case export
        when "engines" then write_engines_csv(csv, engines)
        when "visits" then write_visits_csv(csv, visits)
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

    def stats
      Stat
    end

    # A page gone from the sitemap is no longer checked, so its last answer
    # would count for good.
    def url_infos
      @url_infos ||= UrlInfo.where(:sitemap_page_id.in => SitemapPage.in_sitemap.pluck(:_id)).includes(:sitemap_page).only(:last_crawled_at, :sitemap_page_id).to_a
    end
  end
end
