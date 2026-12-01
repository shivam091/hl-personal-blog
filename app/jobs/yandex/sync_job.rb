# encoding: UTF-8

module Yandex
  # Parts can be synced alone, so running one again doesn't wait on the rest.
  class SyncJob < ApplicationJob
    PARTS = {
      "performance" => [
        "Yandex performance sync",
        "yandex_performance",
        -> { PerformanceSyncService.call }
      ],
      "url_statuses" => [
        "Yandex URL status sync",
        "yandex_url_statuses",
        -> { UrlStatusSyncService.call }
      ],
      "site_health" => [
        "Yandex site health sync",
        "yandex_site_health",
        -> { SiteHealthSyncService.call }
      ],
      "sitemaps" => [
        "Yandex sitemaps sync",
        "yandex_sitemaps",
        -> { SitemapSyncService.call }
      ],
      "recrawls" => [
        "Yandex re-crawl requests sync",
        "yandex_recrawls",
        -> { RecrawlSyncService.call }
      ],
      "history" => [
        "Yandex older data sync",
        "yandex_history",
        -> { HistorySyncService.call }
      ]
    }.freeze

    queue_as :default

    def perform(only: PARTS.keys, request_id: nil)
      PARTS.slice(*only).each_value do |label, kind, sync|
        result = SyncRequest.track(kind, request_id: (request_id if only.one?)) do
          sync.call
        end
        Rails.logger.info("#{label}: #{result.summary}")
        result.errors.each { |error| Rails.logger.warn("#{label}: #{error}") }
      end
    end
  end
end
