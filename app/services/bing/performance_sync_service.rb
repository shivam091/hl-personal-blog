# encoding: UTF-8

module Bing
  # Bing hands back every day it keeps in one answer and takes no range, so
  # each run copies all of it again, and figures Bing revised are updated.
  class PerformanceSyncService
    # Pages and queries name theirs in the same field, so one reader serves
    # all three.
    REPORTS = {
      "site" => "GetRankAndTrafficStats",
      "page" => "GetPageStats",
      "query" => "GetQueryStats"
    }.freeze

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:site, :client)
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      return result.tap { result.errors << ApiClient::NOT_CONFIGURED } unless @client.configured?
      return result.tap { result.errors << "No Bing site configured (credentials blog.url or bing.site_url)" } if @site.blank?

      synced = SyncLock.hold("bing/performance") do
        REPORTS.each do |report, method|
          Stat.sync(rows(report, method), result, scope: Stat.where(report: report))
        # One refused report shouldn't cost the others.
        rescue ApiClient::Error => e
          result.errors << "Bing #{report} stats: #{e.message}"
        end
      end
      result.errors << "Bing performance: another sync is already running, so this one was skipped" unless synced
      # A setup problem fails every report alike; one line says it.
      result.errors.uniq! { |error| error.sub(/\ABing \w+ stats: /, "") }
      result
    end

    private

    def rows(report, method)
      Array(@client.get(method, siteUrl: @site)).filter_map do |entry|
        date = ApiClient.parse_date(entry["Date"])
        next unless date

        named = entry["Query"].presence
        {
          date: date, report: report,
          page: (named if report == "page"), page_path: (path_of(named) if report == "page"),
          query: (named if report == "query"),
          clicks: entry["Clicks"].to_i, impressions: entry["Impressions"].to_i,
          position: position(entry["AvgImpressionPosition"]), click_position: position(entry["AvgClickPosition"])
        }
      end
    end

    # Bing sends -1 for no position, as for a query never clicked.
    def position(value)
      value.to_f if value.to_f.positive?
    end

    def path_of(url)
      URI.parse(url).path.presence || "/" if url
    rescue URI::InvalidURIError
      nil
    end
  end
end
