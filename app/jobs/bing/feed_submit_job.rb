# encoding: UTF-8

module Bing
  class FeedSubmitJob < ApplicationJob
    queue_as :default

    def perform(request_id: nil)
      result = SyncRequest.track("bing_sitemap_submission", request_id: request_id) { FeedSubmitService.call }
      Rails.logger.info("Bing sitemap submission: #{result.summary}")
      result.errors.each { |error| Rails.logger.warn("Bing sitemap submission: #{error}") }
    end
  end
end
