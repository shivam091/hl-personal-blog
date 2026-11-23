# encoding: UTF-8

module Bing
  # Bing lists links only as they stand, so the page shows the latest day's
  # copy, with the days before it to see links come and go.
  class LinksController < ApplicationController
    def show
      @date = LinkCount.latest_date
      @counts = LinkCount.latest.order_by(count: :desc, url: :asc).to_a
      @links = InboundLink.latest.order_by(target_url: :asc, source_url: :asc).to_a
      @days = LinkCount.only(:date, :count).to_a.group_by(&:date)
        .map { |date, counts| [date, counts.count { |count| count.count.positive? }, counts.sum(&:count)] }.sort.reverse.first(30)
      # Bing lists no pages at all for a site with no links, which leaves the
      # day without a row, so the sync is what tells it from never synced.
      @synced = SyncRequest.last_completed("bing_links") if @date.nil?
    end

    def sync
      SyncRequest.enqueue("bing_links")
      redirect_to bing_links_path,
        notice: "Syncing inbound links from Bing Webmaster Tools in the background. Refresh in a moment to see today's list."
    end
  end
end
