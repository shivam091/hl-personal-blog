# encoding: UTF-8

module Bing
  # Feeds no longer listed are kept, since one dropping out of Webmaster
  # Tools is worth noticing rather than forgetting.
  class FeedSyncService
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

      synced = SyncLock.hold("bing/feeds") do
        listed = Array(@client.get("GetFeeds", siteUrl: @site))
        feeds = Feed.where(:url.in => listed.map { |entry| entry["Url"] }).index_by(&:url)
        listed.each do |entry|
          next if entry["Url"].blank?

          sync_feed(feeds[entry["Url"]] || Feed.new(url: entry["Url"]), entry, result)
        end
      end
      result.errors << "Bing sitemaps: another sync is already running, so this one was skipped" unless synced
      result
    rescue ApiClient::Error => e
      result.errors << "Bing sitemaps: #{e.message}"
      result
    end

    private

    def sync_feed(feed, entry, result)
      feed.assign_attributes(
        feed_type: entry["Type"],
        status: entry["Status"],
        # Truncated to the millisecond MongoDB stores, so an unchanged time
        # isn't seen as an update.
        submitted_at: ApiClient.parse_time(entry["Submitted"])&.floor(3),
        last_crawled_at: ApiClient.parse_time(entry["LastCrawled"])&.floor(3),
        url_count: entry["UrlCount"].to_i,
        file_size: entry["FileSize"].to_i,
        compressed: entry["Compressed"] == true
      )
      return result.unchanged += 1 unless feed.new_record? || feed.changed?

      outcome = feed.new_record? ? :created : :updated
      if feed.save
        result[outcome] += 1
      else
        result.errors << "#{feed.url}: #{feed.errors.full_messages.to_sentence}"
      end
    end
  end
end
