# encoding: UTF-8

class IndexNowSubmitJob < ApplicationJob
  queue_as :default

  def perform(ids: nil, since: nil, every: false, request_id: nil)
    pages = Bing::IndexNowPage.pages_for(ids: ids, since: since && Date.iso8601(since), every: every)
    result = SyncRequest.track("index_now", request_id: request_id) do
      IndexNowSubmitService.call(pages: pages)
    end
    Rails.logger.info("IndexNow: #{result.summary}")
    result.errors.each { |error| Rails.logger.warn("IndexNow: #{error}") }
  end
end
