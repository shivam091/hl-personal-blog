# encoding: UTF-8

module Bing
  # Bing answers these one query or page at a time, so only the site's top
  # ones are asked about, picked from the query and page report the
  # performance sync copies. Each answer is every day Bing keeps, so each
  # run copies all of it again, and figures Bing revised are updated.
  class QueryDetailSyncService
    extend Callable

    MAX_QUERIES = 10
    MAX_PAGES = 10
    # Ten calls a minute, since Bing answered ThrottleHost after about 18
    # back to back.
    PAUSE = 6
    THROTTLED = "Bing query details: Bing is throttling calls, so the rest wait for the next run"

    def initialize(options = {})
      options.assert_valid_keys(:site, :client, :queries, :pages, :pause)
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
      @queries = options.fetch(:queries) do
        Stat.top(:query, limit: MAX_QUERIES)
      end
      @pages = options.fetch(:pages) { Stat.top(:page, limit: MAX_PAGES) }
      @pause = options.fetch(:pause, PAUSE)
      @calls = 0
    end

    def call
      result = SyncResult.empty
      unless @client.configured?
        return result.tap { result.errors << ApiClient::NOT_CONFIGURED }
      end
      if @site.blank?
        return result.tap do
          result.errors << "No Bing site configured (credentials blog.url or bing.site_url)"
        end
      end

      synced = SyncLock.hold("bing/query_details") do
        steps(result).each do |label, step|
          step.call
        rescue ApiClient::Error => e
          break result.errors << THROTTLED if e.throttled?

          result.errors << "Bing #{label}: #{e.message}"
        end
      end
      result.errors << "Bing query details: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def steps(result)
      by_query = @queries.flat_map do |query|
        [
          [
            "traffic of \"#{query}\"",
            -> { QueryTrafficStat.sync(traffic_rows(query), result) }
          ],
          [
            "pages of \"#{query}\"",
            -> { QueryPageStat.sync(query_page_rows(query), result) }
          ]
        ]
      end
      by_page = @pages.map do |page|
        [
          "queries of #{page}",
          -> { QueryPageStat.sync(page_query_rows(page), result) }
        ]
      end
      by_query + by_page
    end

    def traffic_rows(query)
      get("GetQueryTrafficStats", query: query).filter_map do |entry|
        date = ApiClient.parse_date(entry["Date"])
        {
          date: date,
          query: query,
          clicks: entry["Clicks"].to_i,
          impressions: entry["Impressions"].to_i
        } if date
      end
    end

    # The page comes in the field Bing calls Query, as in its page report.
    def query_page_rows(query)
      get("GetQueryPageStats", query: query).filter_map do |entry|
        stat_row(entry, query: query, page: entry["Query"])
      end
    end

    def page_query_rows(page)
      get("GetPageQueryStats", page: page).filter_map do |entry|
        stat_row(entry, query: entry["Query"], page: page)
      end
    end

    def stat_row(entry, query:, page:)
      date = ApiClient.parse_date(entry["Date"])
      return unless date && query.present? && page.present?

      {
        date: date,
        query: query,
        page: page,
        page_path: IndexCoverage.path_of(page),
        clicks: entry["Clicks"].to_i,
        impressions: entry["Impressions"].to_i,
        position: position(entry["AvgImpressionPosition"]),
        click_position: position(entry["AvgClickPosition"])
      }
    end

    def get(method, **params)
      sleep(@pause) if @calls.positive? && @pause.positive?
      @calls += 1
      Array(@client.get(method, siteUrl: @site, **params))
    end

    # Bing sends -1 for no position, as for a query never clicked.
    def position(value)
      value.to_f if value.to_f.positive?
    end
  end
end
