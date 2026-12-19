# encoding: UTF-8

module Reports
  class GoogleInsightsController < ApplicationController
    include BlogStatsFilters

    def index
      load_blog_stats
      @card_granularities = %i[clicks impressions appearances branded].index_with do |card|
        ChartGranularity.new(params, period: @period, param: :"#{card}_by")
      end
      load_google_summaries
      @query_groups = Google::SearchConsole::QueryGroups.new(
        @period,
        country: @stats.country
      )
      # Read for any other country, the groups' changes would disagree with the totals'.
      if @search.compared?
        @previous_query_groups = Google::SearchConsole::QueryGroups.new(
          @period.previous,
          country: @period.previous.country || @stats.country
        )
      end

      respond_to do |format|
        format.html
        format.csv do
          exports = Google::SearchConsole::Summary::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          send_csv @search.to_csv(export, blog_stats: @stats),
                   filename: "google-insights-#{export}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{exports[export]}, #{@period}"
        end
      end
    end
  end
end
