# encoding: UTF-8

module Seznam
  class SyncJob < ApplicationJob
    PARTS = {
      "indexing" => [
        "Seznam indexing sync",
        "seznam_indexing",
        -> { IndexingSyncService.call }
      ],
      "url_statuses" => [
        "Seznam URL status sync",
        "seznam_url_statuses",
        -> { UrlStatusSyncService.call }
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
