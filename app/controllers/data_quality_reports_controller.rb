# encoding: UTF-8

class DataQualityReportsController < ApplicationController
  include BlogStatsFilters

  def show
    load_blog_stats
    @granularity = ChartGranularity.new(params, period: @period)
    @mixpanel = Mixpanel::Summary.new(@period, country: @stats.country)
    comparison = ViewComparison.new(@stats, @mixpanel)
    @rows = comparison.rows
    @previous_rows = comparison.previous_by_path

    respond_to do |format|
      format.html do
        @search = Google::SearchConsole::Summary.new(@period)
        @lifetime_hits = PageView.hit_totals
        @syncs = SyncRequest.freshness
        @coverage = IndexCoverage.new
      end
      format.csv do
        send_csv comparison.to_csv,
                 filename: "views-blog-vs-mixpanel-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                 detail: "Blog vs Mixpanel views, #{@period}"
      end
    end
  end
end
