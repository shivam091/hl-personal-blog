# encoding: UTF-8

module Bing
  # Bing lists these only as they stand, so the page shows the latest day's
  # copy, with the days before it to see when an issue came or went.
  class CrawlIssuesController < ApplicationController
    def show
      @date = CrawlIssue.latest_date
      @issues = CrawlIssue.latest.order_by(in_links: :desc, url: :asc).to_a
      @crawl_day = CrawlStat.order(date: :desc).first if @issues.empty?
      @issue_days = day_counts(CrawlIssue)
      @blocked_urls = BlockedUrl.latest.order_by(url: :asc).to_a
      @blocked_date = BlockedUrl.latest_date
      @setting = CrawlSetting.order(date: :desc).first
    end

    def sync
      SyncRequest.enqueue("bing_crawl_issues")
      redirect_to bing_crawl_issues_path,
                  notice: "Syncing crawl issues from Bing Webmaster Tools in the background. Refresh in a moment to see the latest list."
    end

    private

    # Only days with an issue have rows, so a day synced clean shows as none.
    def day_counts(model)
      model.pluck(:date).tally.sort.reverse.first(30)
    end
  end
end
