# encoding: UTF-8

module Bing
  # Bing fetches a submitted sitemap again by itself, so this is for adding
  # it, or for a change that shouldn't wait for Bing's next visit.
  class FeedSubmitService
    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:site, :sitemap, :client, :refresh)
      @site = options.fetch(:site) { ApiClient.site_url }
      @sitemap = options.fetch(:sitemap) { Blog.sitemap_url }
      @client = options.fetch(:client) { ApiClient.new }
      @refresh = options.fetch(:refresh, FeedSyncService)
    end

    def call
      result = SyncResult.empty
      return result.tap { result.errors << ApiClient::NOT_CONFIGURED } unless @client.configured?
      return result.tap { result.errors << "No sitemap configured (credentials blog.url)" } if @site.blank? || @sitemap.blank?

      @client.post("SubmitFeed", siteUrl: @site, feedUrl: @sitemap)
      result.updated += 1
      # So the sitemap is listed straight away. A refresh that fails doesn't
      # undo the submission, so its errors are only noted.
      result.errors.concat(@refresh.call.errors) if @refresh
      result
    rescue ApiClient::Error => e
      result.errors << "Bing sitemap submission: #{e.message}"
      result
    end
  end
end
