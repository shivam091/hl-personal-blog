# encoding: UTF-8

module Reports
  class MessagesController < ApplicationController
    include BlogStatsFilters

    def index
      load_blog_stats
      @granularity = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE
      )
      @messages = MessageStats.new(
        @period,
        country: @stats.country,
        by: @granularity.by
      )

      respond_to do |format|
        format.html
        format.csv do
          send_csv @messages.to_csv,
                   filename: "messages-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "Messages, #{@period}"
        end
      end
    end
  end
end
