# encoding: UTF-8

module Brave
  class IndexSyncJob < ApplicationJob
    queue_as :default

    def perform(request_id: nil)
      result = SyncRequest.track("brave_index", request_id: request_id) { IndexSyncService.call }
      Rails.logger.info("Brave index sync: #{result.summary}")
      result.errors.each { |error| Rails.logger.warn("Brave index sync: #{error}") }
    end
  end
end
