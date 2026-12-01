# encoding: UTF-8

module Yandex
  # Yandex takes one page a call and only so many a day, so the quota is
  # checked first and what doesn't fit is named rather than refused.
  class RecrawlSubmitService
    extend Callable

    # A call each, so more at once would hold the job up for too long.
    MAX_URLS = 100
    # By then it's Yandex that isn't answering rather than the pages.
    MAX_FAILURES = 3
    QUOTA_CACHE = "yandex/recrawl_quota"
    QUOTA_SPENT = 429
    ALREADY_ASKED = 409

    Quota = Struct.new(:daily, :left, :error, keyword_init: true)

    class << self
      # Cached briefly, so opening the page doesn't ask Yandex every time.
      def quota(client: ApiClient.new)
        problem = client.setup_problem
        return Quota.new(error: problem) if problem

        Rails.cache.fetch(QUOTA_CACHE, expires_in: 10.minutes) do
          fetch_quota(client)
        end
      rescue ApiClient::Error => e
        Quota.new(error: e.message)
      end

      def fetch_quota(client)
        answer = client.get("recrawl/quota")
        Quota.new(
          daily: answer["daily_quota"].to_i,
          left: answer["quota_remainder"].to_i
        )
      end
    end

    # Without URLs, the waiting pages, so a resync from Sync requests sends
    # what's due rather than nothing.
    def initialize(options = {})
      options.assert_valid_keys(:urls, :client)
      @urls = options[:urls]
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      submitted = SyncLock.hold("yandex/recrawl_submission") do
        urls = (@urls || RecrawlRequest.waiting_urls.first(MAX_URLS)).uniq
        next if urls.empty?

        left = self.class.fetch_quota(@client).left
        next result.errors << "Yandex's daily re-crawl quota is used up, so nothing was sent. Try again tomorrow." if left <= 0

        if urls.size > left
          result.errors << "Yandex's daily quota allows #{left} more, so #{urls.size - left} of #{urls.size} weren't sent. Send them tomorrow."
        end
        submit_all(urls.first(left), result)
      ensure
        Rails.cache.delete(QUOTA_CACHE)
      end
      result.errors << "Yandex re-crawl requests: another run is already going, so this one was skipped" unless submitted
      result
    rescue ApiClient::Error => e
      result.errors << "Yandex re-crawl quota: #{e.message}"
      result
    end

    private

    def submit_all(urls, result)
      failures = 0
      urls.each_with_index do |url, index|
        submit(url)
        result.created += 1
        failures = 0
      rescue ApiClient::Error => e
        next result.unchanged += 1 if e.status == ALREADY_ASKED

        rest = urls.size - index
        break result.errors << "Yandex's daily re-crawl quota ran out, so #{rest} of #{urls.size} weren't sent. Send them tomorrow." if e.status == QUOTA_SPENT

        RecrawlRequest.create!(
          url: url,
          state: RecrawlRequest::REFUSED,
          requested_at: Time.current,
          error: e.message
        )
        result.errors << "#{url}: #{e.message}"
        failures += 1
        if failures == MAX_FAILURES && rest > 1
          break result.errors << "Stopped after #{MAX_FAILURES} failures in a row, with #{rest - 1} left unsent"
        end
      end
    end

    def submit(url)
      answer = @client.post("recrawl/queue", url: url)
      RecrawlRequest.create!(
        task_id: answer["task_id"],
        url: url,
        state: "IN_PROGRESS",
        requested_at: Time.current
      )
    end
  end
end
