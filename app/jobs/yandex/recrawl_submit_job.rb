# encoding: UTF-8

module Yandex
  class RecrawlSubmitJob < ApplicationJob
    queue_as :default

    def perform(urls: nil, request_id: nil)
      result = SyncRequest.track("yandex_recrawl_submission", request_id: request_id) do
        RecrawlSubmitService.call(urls: urls)
      end
      Rails.logger.info("Yandex re-crawl submission: #{result.summary}")
      result.errors.each do |error|
        Rails.logger.warn("Yandex re-crawl submission: #{error}")
      end
    end
  end
end
