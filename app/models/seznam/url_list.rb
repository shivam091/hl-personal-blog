# encoding: UTF-8

module Seznam
  class UrlList < Bing::UrlList
    private

    def limit
      ReindexSubmitService::MAX_URLS
    end
  end
end
