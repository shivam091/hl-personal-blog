# encoding: UTF-8

class AnalyticsInsightReportsController < ApplicationController
  include BlogStatsFilters

  TRENDS = Mixpanel::Insights::TREND_FIELDS.map(&:to_s).freeze

  def show
    load_blog_stats
    @insights = Mixpanel::Insights.new(@period, country: @stats.country)
    @granularity = ChartGranularity.new(params, period: @period)
    @trend = params[:trend].presence_in(TRENDS) || TRENDS.first
    @published = FeedEntry.published_names(@period)
    @gap_shifts = PageGapShift.new(@period)

    respond_to do |format|
      format.html
      format.csv do
        exports = Mixpanel::Insights::EXPORTS
        export = params[:export].presence_in(exports.keys) || exports.keys.first
        send_csv @insights.to_csv(export),
                 filename: "analytics-insights-#{export}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                 detail: "#{exports[export]}, #{@period}"
      end
    end
  end
end
