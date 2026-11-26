# encoding: UTF-8

module Bing
  # A batch at a time, never-fetched pages first, then the stalest, so daily
  # runs work through the whole blog in turn.
  class UrlInfoSyncService
    extend Callable

    DEFAULT_LIMIT = 100
    # A refused key or a spent quota fails every page alike, so the run stops
    # instead of spending the rest of the batch on the same error.
    MAX_CONSECUTIVE_ERRORS = 3
    # Bing answered ThrottleHost after about 18 lookups back to back, and a
    # 1 s pace still lost a tenth of a 492-page run to timeouts and throttling.
    # A slow answer has already spaced Bing's calls out, so it counts toward
    # the wait rather than adding to it.
    PACE = 6
    # Timeouts, throttling and Bing's own hiccups pass on their own, so the
    # page is asked again before it's written off.
    ATTEMPTS = 3
    # Bing doesn't say how long a throttle lasts; a minute was enough to clear it.
    THROTTLE_WAIT = 60
    # Bing failing again after a wait needs more room, not the same again.
    RETRY_WAIT = 15
    PROGRESS_EVERY = 10
    # A full sitemap at PACE takes about 50 minutes before any retry waits,
    # past SyncLock's usual hour, so a second run could start alongside it.
    LOCK_TTL = 2.hours
    THROTTLED = "Bing URL inspection: Bing kept throttling lookups, so the remaining pages wait for the next run"

    class << self
      # A refusal names the key, the site or the quota and would only be
      # refused again, while these say nothing about the page.
      def transient?(error)
        return true if error.throttled?
        return true if error.message.include?("UnknownError")

        status = error.status
        status.nil? || status == 429 || status >= 500
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:limit, :ids, :site, :client, :pace, :sleeper, :clock, :progress)
      @limit = options.fetch(:limit, DEFAULT_LIMIT).to_i.clamp(1..)
      @ids = options[:ids]
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
      @pace = options.fetch(:pace, PACE)
      @sleeper = options.fetch(:sleeper) { ->(seconds) { sleep(seconds) } }
      @clock = options.fetch(:clock) do
        -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      end
      @progress = options[:progress]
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

      synced = SyncLock.hold("bing/url_info", ttl: LOCK_TTL) do
        pages = pages_due
        consecutive_errors = 0
        pages.each_with_index do |page, index|
          fetch(page, result)
          consecutive_errors = 0
        rescue ApiClient::Error => e
          break result.errors << THROTTLED if e.throttled?

          result.errors << "Bing URL info of #{page.url}: #{e.message}"
          break if (consecutive_errors += 1) >= MAX_CONSECUTIVE_ERRORS
        ensure
          report_progress(index + 1, pages.size)
        end
      end
      result.errors << "Bing URL inspection: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def pages_due
      return SitemapPage.where(:_id.in => @ids).to_a if @ids.present?

      fetched = UrlInfo.pluck(:sitemap_page_id, :fetched_at).to_h
      SitemapPage.in_sitemap.only(:url).to_a
        .sort_by do |page|
          [fetched.key?(page.id) ? 1 : 0, fetched[page.id] || Time.at(0), page.url]
        end
        .first(@limit)
    end

    # A refusal is kept on the page and re-raised, so it takes its turn like
    # the rest instead of being first in line every day. Throttling isn't the
    # page's doing, so the page keeps what it had and goes first next run.
    def fetch(page, result)
      info = UrlInfo.find_or_initialize_by(sitemap_page_id: page.id)
      answer = lookup(page) || {}
      info.assign_attributes(
        url: page.url,
        fetched_at: Time.current,
        error: nil,
        http_status: answer["HttpStatus"].to_i.nonzero?,
        last_crawled_at: ApiClient.parse_time(answer["LastCrawledDate"])&.floor(3),
        discovered_at: ApiClient.parse_time(answer["DiscoveryDate"])&.floor(3),
        document_size: answer["DocumentSize"]&.to_i,
        anchor_count: answer["AnchorCount"]&.to_i,
        child_url_count: answer["TotalChildUrlCount"]&.to_i,
        is_page: answer["IsPage"]
      )
      outcome = info.new_record? ? :created : :updated
      if info.save
        result[outcome] += 1
      else
        result.errors << "#{page.url}: #{info.errors.full_messages.to_sentence}"
      end
    rescue ApiClient::Error => e
      raise if e.throttled?

      info.assign_attributes(
        url: page.url,
        fetched_at: Time.current,
        error: e.message
      )
      info.save
      raise
    end

    def lookup(page)
      attempt = 1
      begin
        wait_turn
        @client.get("GetUrlInfo", siteUrl: @site, url: page.url)
      rescue ApiClient::Error => e
        raise if attempt >= ATTEMPTS || !self.class.transient?(e)

        @sleeper.call(e.throttled? ? THROTTLE_WAIT : RETRY_WAIT * (2**(attempt - 1)))
        attempt += 1
        retry
      end
    end

    def wait_turn
      if @last_started && @pace.positive?
        remaining = @last_started + @pace - @clock.call
        @sleeper.call(remaining) if remaining.positive?
      end
      @last_started = @clock.call
    end

    def report_progress(done, total)
      if @progress && ((done % PROGRESS_EVERY).zero? || done == total)
        @progress.call(done, total)
      end
    end
  end
end
