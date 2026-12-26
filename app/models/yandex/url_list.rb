# encoding: UTF-8

module Yandex
  class UrlList < Bing::UrlList
    private

    def limit
      RecrawlSubmitService::MAX_URLS
    end
  end
end
