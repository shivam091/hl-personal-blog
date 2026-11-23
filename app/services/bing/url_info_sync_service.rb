# encoding: UTF-8

module Bing
  # A batch at a time, never-fetched pages first, then the stalest, so daily
  # runs work through the whole blog in turn.
  class UrlInfoSyncService
    DEFAULT_LIMIT = 100
    # A refused key or a spent quota fails every page alike, so the run stops
    # instead of spending the rest of the batch on the same error.
    MAX_CONSECUTIVE_ERRORS = 3
    # Bing answered ThrottleHost after about 18 lookups back to back.
    PAUSE = 1
    THROTTLED = "Bing URL inspection: Bing is throttling lookups, so the remaining pages wait for the next run"

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:limit, :ids, :site, :client, :pause)
      @limit = options.fetch(:limit, DEFAULT_LIMIT).to_i.clamp(1..)
      @ids = options[:ids]
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
      @pause = options.fetch(:pause, PAUSE)
    end

    def call
      result = SyncResult.empty
      return result.tap { result.errors << ApiClient::NOT_CONFIGURED } unless @client.configured?
      return result.tap { result.errors << "No Bing site configured (credentials blog.url or bing.site_url)" } if @site.blank?

      synced = SyncLock.hold("bing/url_info") do
        consecutive_errors = 0
        pages_due.each_with_index do |page, index|
          sleep(@pause) if index.positive? && @pause.positive?
          fetch(page, result)
          consecutive_errors = 0
        rescue ApiClient::Error => e
          break result.errors << THROTTLED if e.throttled?

          result.errors << "Bing URL info of #{page.url}: #{e.message}"
          break if (consecutive_errors += 1) >= MAX_CONSECUTIVE_ERRORS
        end
      end
      result.errors << "Bing URL inspection: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def pages_due
      return CrawledPage.where(:_id.in => @ids).to_a if @ids.present?

      fetched = UrlInfo.pluck(:crawled_page_id, :fetched_at).to_h
      CrawledPage.in_sitemap.only(:url).to_a
        .sort_by { |page| [fetched.key?(page.id) ? 1 : 0, fetched[page.id] || Time.at(0), page.url] }
        .first(@limit)
    end

    # A refusal is kept on the page and re-raised, so it takes its turn like
    # the rest instead of being first in line every day. Throttling isn't the
    # page's doing, so the page keeps what it had and goes first next run.
    def fetch(page, result)
      info = UrlInfo.find_or_initialize_by(crawled_page_id: page.id)
      answer = @client.get("GetUrlInfo", siteUrl: @site, url: page.url) || {}
      info.assign_attributes(
        url: page.url, fetched_at: Time.current, error: nil,
        http_status: answer["HttpStatus"].to_i.nonzero?,
        last_crawled_at: ApiClient.parse_time(answer["LastCrawledDate"])&.floor(3),
        discovered_at: ApiClient.parse_time(answer["DiscoveryDate"])&.floor(3),
        document_size: answer["DocumentSize"]&.to_i, anchor_count: answer["AnchorCount"]&.to_i,
        child_url_count: answer["TotalChildUrlCount"]&.to_i, is_page: answer["IsPage"]
      )
      outcome = info.new_record? ? :created : :updated
      info.save ? result[outcome] += 1 : result.errors << "#{page.url}: #{info.errors.full_messages.to_sentence}"
    rescue ApiClient::Error => e
      raise if e.throttled?

      info.assign_attributes(url: page.url, fetched_at: Time.current, error: e.message)
      info.save
      raise
    end
  end
end
