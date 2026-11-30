# encoding: UTF-8

module Yandex
  # Yandex reads a sitemap again by itself and refuses one added twice, so
  # one it already has is put forward for a priority re-crawl instead. Only
  # ten of those a month are allowed, so it's never done on a schedule.
  class SitemapSubmitService
    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:sitemap, :client, :refresh)
      @sitemap = options.fetch(:sitemap) { Blog.sitemap_url }
      @client = options.fetch(:client) { ApiClient.new }
      @refresh = options.fetch(:refresh, SitemapSyncService)
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      id = known_id
      if id
        @client.newer.post("sitemaps/#{id}/recrawl", {})
        requested_at = Time.current
      else
        @client.post("user-added-sitemaps", url: @sitemap)
      end
      result.updated += 1
      # So the page shows it straight away. A refresh that fails doesn't undo
      # the submission, so its errors are only noted.
      result.errors.concat(@refresh.call.errors) if @refresh
      Sitemap.where(url: @sitemap).update_all(recrawl_requested_at: requested_at) if requested_at
      result
    rescue ApiClient::Error => e
      result.errors << "Yandex sitemap submission: #{e.message}"
      result
    end

    private

    # The robot's own list first, as re-crawls go by the ids in it.
    def known_id
      %w[sitemaps user-added-sitemaps].each do |path|
        found = Array(@client.get(path, limit: SitemapSyncService::LIMIT)["sitemaps"]).find { |entry| entry["sitemap_url"] == @sitemap }
        return found["sitemap_id"] if found
      end
      nil
    end
  end
end
