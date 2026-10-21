# encoding: UTF-8

class DataQualityReportsController < ApplicationController
  include BlogStatsFilters

  def show
    load_blog_stats
    @search = Google::SearchConsole::Summary.new(@period)
    @lifetime_hits = PageView.hit_totals
    @syncs = SyncRequest.freshness
    @coverage = IndexCoverage.new
  end
end
