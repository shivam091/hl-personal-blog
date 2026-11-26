# encoding: UTF-8

module Bing
  # Parts can be synced alone, so refreshing sitemaps doesn't wait on the
  # rest.
  class SyncJob < ApplicationJob
    PARTS = {
      "performance" => [
        "Bing performance sync",
        "bing_performance",
        ->(**) { PerformanceSyncService.call }
      ],
      "sitemaps" => [
        "Bing sitemaps sync",
        "bing_sitemaps",
        ->(**) { FeedSyncService.call }
      ],
      "crawl" => [
        "Bing crawl stats sync",
        "bing_crawl",
        ->(**) { CrawlStatsSyncService.call }
      ],
      "crawl_issues" => [
        "Bing crawl issues sync",
        "bing_crawl_issues",
        ->(**) { CrawlIssueSyncService.call }
      ],
      "query_details" => [
        "Bing query details sync",
        "bing_query_details",
        ->(**) { QueryDetailSyncService.call }
      ],
      "keywords" => [
        "Bing keyword stats sync",
        "bing_keywords",
        ->(**) { KeywordSyncService.call }
      ],
      "url_inspections" => [
        "Bing URL inspection sync",
        "bing_url_inspections",
        ->(limit:, ids:) {
          UrlInfoSyncService.call(limit: limit || UrlInfoSyncService::DEFAULT_LIMIT, ids: ids)
        }
      ]
    }.freeze

    queue_as :default

    def perform(only: PARTS.keys, limit: nil, ids: nil, request_id: nil)
      PARTS.slice(*only).each_value do |label, kind, sync|
        result = SyncRequest.track(kind, request_id: (request_id if only.one?)) do
          sync.call(limit: limit, ids: ids)
        end
        Rails.logger.info("#{label}: #{result.summary}")
        result.errors.each { |error| Rails.logger.warn("#{label}: #{error}") }
      end
    end
  end
end
