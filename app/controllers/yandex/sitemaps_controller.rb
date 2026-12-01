# encoding: UTF-8

module Yandex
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
        label: "Last read"
      )
    ].freeze
    STATUS_TABS = Filtering::Tabs.new(
      :status,
      field: nil,
      label: "Filter by status",
      choices: {
        "read" => ["Read", {"last_crawled_at" => {"$ne" => nil}}],
        "waiting" => ["Not read yet", {"last_crawled_at" => nil}],
        "errors" => ["With errors", {"error_count" => {"$gt" => 0}}]
      }
    )
    LIST_LAYOUT = "yandex_sitemaps"

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      sitemaps = @filtering.apply(Sitemap.all).order_by(url: :asc)

      respond_to do |format|
        format.html do
          @sitemaps = sitemaps.to_a
          @tab_counts = @filtering.tab_counts(Sitemap.all)
          @own = Sitemap.where(url: Blog.sitemap_url).first
          @changed = @own&.pages_changed.to_i
        end
        format.csv do
          send_csv Sitemap.to_csv(sitemaps),
                   filename: "yandex-sitemaps-#{Date.current.iso8601}.csv"
        end
      end
    end

    def submit
      SyncRequest.enqueue("yandex_sitemap_submission")
      redirect_to yandex_sitemaps_path,
                  notice: "Submitting the sitemap to Yandex in the background. Refresh in a moment to see how it went."
    end

    def sync
      SyncRequest.enqueue("yandex_sitemaps")
      redirect_to yandex_sitemaps_path,
                  notice: "Syncing sitemaps from Yandex Webmaster in the background. Refresh in a moment to see the latest status."
    end
  end
end
