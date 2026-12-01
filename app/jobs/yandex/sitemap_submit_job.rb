# encoding: UTF-8

module Yandex
  class SitemapSubmitJob < ApplicationJob
    queue_as :default

    def perform(request_id: nil)
      result = SyncRequest.track("yandex_sitemap_submission", request_id: request_id) do
        SitemapSubmitService.call
      end
      Rails.logger.info("Yandex sitemap submission: #{result.summary}")
      result.errors.each do |error|
        Rails.logger.warn("Yandex sitemap submission: #{error}")
      end
    end
  end
end
