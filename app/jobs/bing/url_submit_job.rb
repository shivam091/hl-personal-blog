# encoding: UTF-8

module Bing
  class UrlSubmitJob < ApplicationJob
    queue_as :default

    def perform(urls: nil, request_id: nil)
      result = SyncRequest.track("bing_url_submission", request_id: request_id) do
        UrlSubmitService.call(urls: urls)
      end
      Rails.logger.info("Bing URL submission: #{result.summary}")
      result.errors.each do |error|
        Rails.logger.warn("Bing URL submission: #{error}")
      end
    end
  end
end
