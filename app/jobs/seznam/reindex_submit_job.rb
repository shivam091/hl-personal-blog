# encoding: UTF-8

module Seznam
  class ReindexSubmitJob < ApplicationJob
    queue_as :default

    def perform(urls: nil, request_id: nil)
      result = SyncRequest.track("seznam_reindex_submission", request_id: request_id) { ReindexSubmitService.call(urls: urls) }
      Rails.logger.info("Seznam reindex submission: #{result.summary}")
      result.errors.each { |error| Rails.logger.warn("Seznam reindex submission: #{error}") }
    end
  end
end
