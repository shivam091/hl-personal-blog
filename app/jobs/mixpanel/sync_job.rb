# encoding: UTF-8

module Mixpanel
  class SyncJob < ApplicationJob
    queue_as :default

    # Not always today, so a range in the past can be backfilled.
    def perform(days = SyncService::DEFAULT_DAYS, ending = nil, request_id: nil)
      today = ending ? Date.iso8601(ending) : Date.current
      result = SyncRequest.track("mixpanel", request_id: request_id, **SyncRequest.range(days, today)) do
        SyncService.call(days: days, to: today)
      end
      Rails.logger.info("Mixpanel sync: #{result.summary}")
      result.errors.each do |error|
        Rails.logger.warn("Mixpanel sync: #{error}")
      end
    end
  end
end
