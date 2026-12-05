# encoding: UTF-8

module Google
  module SafeBrowsing
    class SyncJob < ApplicationJob
      queue_as :default

      def perform(request_id: nil)
        result = SyncRequest.track("safe_browsing", request_id: request_id) do
          SyncService.call
        end
        Rails.logger.info("Safe Browsing sync: #{result.summary}")
        result.errors.each do |error|
          Rails.logger.warn("Safe Browsing sync: #{error}")
        end
      end
    end
  end
end
