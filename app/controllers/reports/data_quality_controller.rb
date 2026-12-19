# encoding: UTF-8

module Reports
  class DataQualityController < ApplicationController
    include BlogStatsFilters

    def show
      load_blog_stats
      @granularity = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE
      )
      @mixpanel = Mixpanel::Summary.new(
        @period,
        country: @stats.country,
        likely_bots: true
      )
      comparison = ViewComparison.new(@stats, @mixpanel)
      @rows = comparison.rows
      @previous_rows = comparison.previous_by_path
      @mixpanel_share = comparison.share

      respond_to do |format|
        format.html do
          @search = Google::SearchConsole::Summary.new(@period)
          @lifetime_hits = PageView.hit_totals
          @engaged = EngagedViews.new(@stats)
          @engaged_by = ChartGranularity.new(
            params,
            period: @period,
            since: ChartGranularity::NEW_SOURCES_SINCE,
            param: :engaged_by
          )
          @steps_by = ChartGranularity.new(
            params,
            period: @period,
            since: ChartGranularity::NEW_SOURCES_SINCE,
            param: :steps_by
          )
          @suspects_since = PageView.suspect_first_day
          @suspects = PageView.suspects_within(@period)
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
end
