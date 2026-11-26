# encoding: UTF-8

module Bing
  class CrawlStatsSyncService
    extend Callable

    # Bing's names, kept here so the model reads in the blog's own words.
    FIELDS = {
      crawled_pages: "CrawledPages",
      crawl_errors: "CrawlErrors",
      in_index: "InIndex",
      in_links: "InLinks",
      code_2xx: "Code2xx",
      code_301: "Code301",
      code_302: "Code302",
      code_4xx: "Code4xx",
      code_5xx: "Code5xx",
      other_codes: "AllOtherCodes",
      blocked_by_robots_txt: "BlockedByRobotsTxt",
      dns_failures: "DnsFailures",
      connection_timeouts: "ConnectionTimeout",
      contains_malware: "ContainsMalware"
    }.freeze

    def initialize(options = {})
      options.assert_valid_keys(:site, :client)
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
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

      synced = SyncLock.hold("bing/crawl") do
        days = rows
        # An empty answer is more likely a hiccup than Bing forgetting every
        # day at once, so it doesn't pass for a sync that went well.
        if days.empty?
          result.errors << "Bing crawl stats: Bing returned no days"
        else
          CrawlStat.sync(days, result)
        end
      end
      result.errors << "Bing crawl stats: another sync is already running, so this one was skipped" unless synced
      result
    rescue ApiClient::Error => e
      result.errors << "Bing crawl stats: #{e.message}"
      result
    end

    private

    def rows
      Array(@client.get("GetCrawlStats", siteUrl: @site)).filter_map do |entry|
        date = ApiClient.parse_date(entry["Date"])
        {date: date, **FIELDS.transform_values { |name| entry[name].to_i }} if date
      end
    end
  end
end
