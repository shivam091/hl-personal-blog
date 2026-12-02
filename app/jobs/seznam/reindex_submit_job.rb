# encoding: UTF-8

module Seznam
  class ReindexSubmitJob < ApplicationJob
    queue_as :default

    def perform(urls: nil, request_id: nil)
      result = SyncRequest.track("seznam_reindex_submission", request_id: request_id) do
        ReindexSubmitService.call(urls: urls)
      end
      Rails.logger.info("Seznam reindex submission: #{result.summary}")
      result.errors.each do |error|
        Rails.logger.warn("Seznam reindex submission: #{error}")
      end
    end
  end
end
