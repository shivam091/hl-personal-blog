# encoding: UTF-8

module Bing
  class SitemapsController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. sitemap.xml"
      ),
      Filtering::DateRange.new(
        :crawled,
        field: :last_crawled_at,
        label: "Last crawled"
      )
    ].freeze
    # Bing documents no list of statuses, so only its one plain success is
    # told apart from the rest.
    STATUS_TABS = Filtering::Tabs.new(
      :status,
      field: :status,
      label: "Filter by status",
      choices: {
        "success" => ["Success", /\Asuccess\z/i],
        "other" => ["Other status", {"$not" => /\Asuccess\z/i}]
      }
    )
    LIST_LAYOUT = "bing_sitemaps"

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      feeds = @filtering.apply(Feed.all).order_by(last_crawled_at: :asc, url: :asc)

      respond_to do |format|
        format.html do
          @feeds = feeds.to_a
          @tab_counts = @filtering.tab_counts(Feed.all)
        end
        format.csv do
          send_csv Feed.to_csv(feeds),
                   filename: "bing-sitemaps-#{Date.current.iso8601}.csv"
        end
      end
    end

    def submit
      SyncRequest.enqueue("bing_sitemap_submission")
      redirect_to bing_sitemaps_path,
                  notice: "Submitting the sitemap to Bing in the background. Refresh in a moment to see it listed."
    end

    # Bing only keeps each sitemap's latest state, so there's no range of
    # days to choose.
    def sync
      SyncRequest.enqueue("bing_sitemaps")
      redirect_to bing_sitemaps_path,
                  notice: "Syncing sitemaps from Bing Webmaster Tools in the background. Refresh in a moment to see the latest status."
    end
  end
end
