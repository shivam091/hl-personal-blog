# encoding: UTF-8

module Bing
  # Bing's own submission API, beside IndexNow, for a page that should be
  # crawled soon. Its quota is small and daily, so it's checked first and
  # only what fits is sent; the rest is counted rather than refused whole.
  class UrlSubmitService
    extend Callable

    # The API's ceiling for one request.
    BATCH_SIZE = 500
    QUOTA_CACHE = "bing/url_submission_quota"

    Quota = Struct.new(:daily, :monthly, :error, keyword_init: true)

    class << self
      # Cached briefly, so opening the page doesn't ask Bing every time.
      def quota(site: ApiClient.site_url, client: ApiClient.new)
        unless client.configured?
          return Quota.new(error: ApiClient::NOT_CONFIGURED)
        end

        Rails.cache.fetch(QUOTA_CACHE, expires_in: 10.minutes) do
          fetch_quota(site, client)
        end
      rescue ApiClient::Error => e
        Quota.new(error: e.message)
      end

      def fetch_quota(site, client)
        answer = client.get("GetUrlSubmissionQuota", siteUrl: site) || {}
        Quota.new(
          daily: answer["DailyQuota"].to_i,
          monthly: answer["MonthlyQuota"].to_i
        )
      end
    end

    # Without URLs, the waiting pages, so a resync from Sync requests sends
    # what's due rather than nothing.
    def initialize(options = {})
      options.assert_valid_keys(:urls, :site, :client)
      @urls = options[:urls]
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

      submitted = SyncLock.hold("bing/url_submission") do
        urls = (@urls || UrlSubmission.waiting_urls).uniq
        next if urls.empty?

        allowed = self.class.fetch_quota(@site, @client).daily
        Rails.cache.delete(QUOTA_CACHE)
        next result.errors << "Bing's daily URL submission quota is used up, so nothing was sent. Try again tomorrow, or use IndexNow." if allowed <= 0

        if urls.size > allowed
          result.errors << "Bing's daily quota allows #{allowed} more, so #{urls.size - allowed} of #{urls.size} weren't sent. Send them tomorrow, or use IndexNow."
        end
        urls.first(allowed).each_slice(BATCH_SIZE) do |batch|
          submit(batch, result)
        end
      end
      result.errors << "Bing URL submission: another one is already running, so this one was skipped" unless submitted
      result
    rescue ApiClient::Error => e
      result.errors << "Bing URL submission quota: #{e.message}"
      result
    end

    private

    def submit(batch, result)
      @client.post("SubmitUrlBatch", siteUrl: @site, urlList: batch)
      record(batch, nil)
      result.created += batch.size
    rescue ApiClient::Error => e
      record(batch, e.message)
      result.errors << "Bing refused #{batch.size} #{"URL".pluralize(batch.size)}: #{e.message}"
    end

    def record(batch, error)
      now = Time.current
      UrlSubmission.collection.insert_many(batch.map do |url|
        {url: url, submitted_at: now, error: error}
      end)
    end
  end
end
