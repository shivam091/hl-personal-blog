# encoding: UTF-8

module Brave
  class IndexStatusesController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(:q, field: :url, label: "URL contains", placeholder: "e.g. /post/ or css-grid")
    ].freeze
    STATE_TABS = Filtering::Tabs.new(:state, field: nil, label: "Filter by state",
      choices: {
        "found" => ["Found", -> { {:_id.in => PageStatus.page_ids(found: true)} }],
        "not_found" => ["Not found", -> { {:_id.in => PageStatus.page_ids(found: false)} }],
        "unchecked" => ["Not checked", -> { {:_id.nin => PageStatus.checked_page_ids} }]
      })
    LIST_LAYOUT = "brave_index_statuses"

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      pages = @sorting.apply(@filtering.apply(SitemapPage.in_sitemap))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(pages, params)
          @pages = @pagination.records
          @statuses = PageStatus.where(:sitemap_page_id.in => @pages.map(&:id)).index_by(&:sitemap_page_id)
          @viewed_paths = PageView.paths_with_views(@pages.map(&:url))
          @tab_counts = @filtering.tab_counts(SitemapPage.in_sitemap)
          @quota = Quota.current
        end
        format.csv { send_csv PageStatus.to_csv(pages), filename: "brave-index-status-#{Date.current.iso8601}.csv" }
      end
    end

    def sync
      SyncRequest.enqueue("brave_index")
      redirect_to brave_index_statuses_path,
        notice: "Looking for the sitemap's pages in Brave in the background. It can take several minutes; refresh to see how each stands."
    end

    def check_quota
      quota = Quota.check
      if quota.problem
        redirect_to brave_index_statuses_path, alert: quota.problem, status: :see_other
      else
        redirect_to brave_index_statuses_path, status: :see_other, notice: "Brave accepted the key and has credit for more searches."
      end
    end
  end
end
