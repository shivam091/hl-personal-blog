# encoding: UTF-8

module Bing
  # Bing takes no range, so there's no period to choose.
  class CrawlController < ApplicationController
    CRAWLED_COLOR = "#1d4ed8"
    ERRORS_COLOR = "#b91c1c"
    INDEXED_COLOR = "#047857"
    IN_LINKS_COLOR = "#a16207"
    # Over a month, so months can be picked while Bing has given only weeks.
    LEAST_SPAN = 32

    def show
      @days = CrawlStat.order(date: :asc).to_a

      respond_to do |format|
        format.html do
          @failure_counts = CrawlFailure.day_counts
          load_granularity if @days.any?
        end
        format.csv do
          send_csv CrawlStat.to_csv(@days.reverse),
                   filename: "bing-crawl-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("bing_crawl")
      redirect_to bing_crawl_path,
                  notice: "Syncing crawl figures from Bing Webmaster Tools in the background. Refresh in a moment to see where things stand."
    end

    private

    def load_granularity
      first, last = @days.first.date, @days.last.date
      @span = Period.new({
        from: [first, last - (LEAST_SPAN - 1)].min.iso8601,
        to: last.iso8601
      })
      @granularity = ChartGranularity.new(params, period: @span, since: first)
    end
  end
end
