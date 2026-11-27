# encoding: UTF-8

module Bing
  # Only the days Bing keeps now, so there's no period to choose.
  class CrawlController < ApplicationController
    CRAWLED_COLOR = "#1d4ed8"
    ERRORS_COLOR = "#b91c1c"
    INDEXED_COLOR = "#047857"
    IN_LINKS_COLOR = "#a16207"

    def show
      @days = CrawlStat.order(date: :asc).to_a

      respond_to do |format|
        format.html
        format.csv do
          send_csv CrawlStat.to_csv(@days.reverse), filename: "bing-crawl-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("bing_crawl")
      redirect_to bing_crawl_path,
        notice: "Syncing crawl figures from Bing Webmaster Tools in the background. Refresh in a moment to see where things stand."
    end
  end
end
