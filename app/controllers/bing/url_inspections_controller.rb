# encoding: UTF-8

module Bing
  class UrlInspectionsController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(:q, field: :url, label: "URL contains", placeholder: "e.g. /post/ or css-grid"),
      Filtering::DateRange.new(:crawled, field: :last_crawled_at, label: "Last crawled"),
      Filtering::DateRange.new(:discovered, field: :discovered_at, label: "Discovered")
    ].freeze
    STATE_TABS = Filtering::Tabs.new(:state, field: nil, label: "Filter by state", choices: UrlInfo::STATES)
    UNFETCHED_SHOWN = 10
    LIST_LAYOUT = "bing_url_inspections"

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      infos = @sorting.apply(@filtering.apply(UrlInfo.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(infos, params)
          @url_infos = @pagination.records
          @tab_counts = @filtering.tab_counts(UrlInfo.all)
          # Newest change first, since a page just published is the one
          # likeliest to be waited on.
          unfetched = CrawledPage.in_sitemap.not_in(_id: UrlInfo.distinct(:crawled_page_id))
          @unfetched_count = unfetched.count
          @unfetched = unfetched.order(last_modified_at: :desc).limit(UNFETCHED_SHOWN).to_a
          @daily_states = UrlInfoSnapshot.daily_states
        end
        format.csv do
          send_csv UrlInfo.to_csv(infos), filename: "bing-url-inspections-#{Date.current.iso8601}.csv"
        end
      end
    end

    def show
      @url_info = UrlInfo.find(params[:id])
      @snapshots = UrlInfoSnapshot.history(@url_info.crawled_page_id).to_a

      respond_to do |format|
        format.html
        format.csv do
          send_csv UrlInfoSnapshot.to_csv(@snapshots.reverse), filename: "bing-url-inspection-history-#{Date.current.iso8601}.csv", detail: @url_info.url
        end
      end
    end

    # A batch rather than a range of days, since each page is its own call.
    def sync
      SyncRequest.enqueue("bing_url_inspections", limit: UrlInfoSyncService::DEFAULT_LIMIT)
      redirect_to bing_url_inspections_path,
        notice: "Checking the next #{UrlInfoSyncService::DEFAULT_LIMIT} pages with Bing in the background, never-checked ones first. " \
          "Refresh in a moment to see what Bing knows."
    end

    # For a page that can't wait for its turn in the daily batch.
    def inspect_selected
      ids = selected_ids
      return redirect_back_or_to bing_url_inspections_path, alert: "Select the pages to check first.", status: :see_other if ids.empty?

      request = SyncRequest.create!(kind: "bing_url_inspections", trigger: "admin", limit: ids.size)
      SyncJob.perform_later(only: ["url_inspections"], ids: ids, request_id: request.id.to_s)
      redirect_back_or_to bing_url_inspections_path, status: :see_other,
        notice: "Checking #{helpers.pluralize(ids.size, "page")} with Bing in the background. Refresh in a moment to see what Bing knows."
    end
  end
end
