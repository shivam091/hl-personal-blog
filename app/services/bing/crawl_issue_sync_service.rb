# encoding: UTF-8

module Bing
  # Bing answers these three only as they stand now, so each run keeps the
  # day's copy and earlier days' copies stay, building the history Bing
  # doesn't keep.
  class CrawlIssueSyncService
    extend Callable

    def initialize(options = {})
      options.assert_valid_keys(:site, :client, :date)
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
      @date = options.fetch(:date) { Date.current }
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

      synced = SyncLock.hold("bing/crawl_issues") do
        {
          "crawl issues" => :sync_issues,
          "blocked URLs" => :sync_blocked_urls,
          "crawl settings" => :sync_settings
        }.each do |label, step|
          send(step, result)
        # One refused report shouldn't cost the others.
        rescue ApiClient::Error => e
          result.errors << "Bing #{label}: #{e.message}"
        end
      end
      result.errors << "Bing crawl issues: another sync is already running, so this one was skipped" unless synced
      # A setup problem fails every report alike; one line says it.
      result.errors.uniq! { |error| error.sub(/\ABing [\w ]+?: /, "") }
      result
    end

    private

    def sync_issues(result)
      rows = Array(@client.get("GetCrawlIssues", siteUrl: @site)).filter_map do |entry|
        next if entry["Url"].blank?

        {
          url: entry["Url"],
          http_code: entry["HttpCode"].to_i.nonzero?,
          issues: entry["Issues"].to_i,
          in_links: entry["InLinks"].to_i
        }
      end
      CrawlIssue.snapshot(rows, result, date: @date)
    end

    def sync_blocked_urls(result)
      rows = Array(@client.get("GetBlockedUrls", siteUrl: @site)).filter_map do |entry|
        next if entry["Url"].blank?

        {
          url: entry["Url"],
          entity_type: BlockedUrl::ENTITY_TYPES[entry["EntityType"]],
          request_type: BlockedUrl::REQUEST_TYPES[entry["RequestType"]],
          blocked_on: ApiClient.parse_date(entry["Date"]),
          days_to_expire: entry["DaysToExpire"]&.to_i
        }
      end
      BlockedUrl.snapshot(rows, result, date: @date)
    end

    def sync_settings(result)
      settings = @client.get("GetCrawlSettings", siteUrl: @site)
      unless settings.is_a?(Hash)
        return result.errors << "Bing crawl settings: Bing returned none"
      end

      CrawlSetting.snapshot(
        [
          {
            crawl_rate: crawl_rate(settings["CrawlRate"]),
            crawl_boost_available: settings["CrawlBoostAvailable"],
            crawl_boost_enabled: settings["CrawlBoostEnabled"]
          }
        ],
        result,
        date: @date
      )
    end

    # Bing's JSON sends the bytes as numbers, but its XML as base64, so
    # either is read.
    def crawl_rate(value)
      case value
      when Array then value.map(&:to_i)
      when String then Base64.decode64(value).bytes
      else []
      end
    end
  end
end
