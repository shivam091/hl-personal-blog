# encoding: UTF-8

module Reports
  class MixpanelInsightsController < ApplicationController
    include BlogStatsFilters

    TRENDS = Mixpanel::Insights::TREND_FIELDS.map(&:to_s).freeze

    def index
      load_blog_stats
      @insights = Mixpanel::Insights.new(@period, country: @stats.country)
      @trend_by = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE,
        param: :trend_by
      )
      @frustration_by = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE,
        param: :frustration_by
      )
      @trend = params[:trend].presence_in(TRENDS) || TRENDS.first
      @published = FeedEntry.published_names(@period)

      respond_to do |format|
        format.html
        format.csv do
          exports = Mixpanel::Insights::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          send_csv @insights.to_csv(export),
                   filename: "mixpanel-insights-#{export}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{exports[export]}, #{@period}"
        end
      end
    end
  end
end
