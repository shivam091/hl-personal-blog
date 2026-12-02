# encoding: UTF-8

module Seznam
  class UrlStatusesController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. /post/ or css-grid"
      ),
      Filtering::DateRange.new(
        :crawled,
        field: :last_crawled_at,
        label: "Last crawled"
      ),
      Filtering::DateRange.new(:indexed, field: :indexed_at, label: "Indexed")
    ].freeze
    STATE_TABS = Filtering::Tabs.new(
      :state,
      field: :state,
      label: "Filter by state",
      choices: UrlStatus::STATES.to_h { |state, label| [state, [label, state]] }
    )
    LIST_LAYOUT = "seznam_url_statuses"

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      statuses = @sorting.apply(@filtering.apply(UrlStatus.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(statuses, params)
          @url_statuses = @pagination.records
          @tab_counts = @filtering.tab_counts(UrlStatus.all)
        end
        format.csv do
          send_csv UrlStatus.to_csv(statuses),
                   filename: "seznam-url-status-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("seznam_url_statuses")
      redirect_to seznam_url_statuses_path,
                  notice: "Asking Seznam about every page in the sitemap in the background, which takes a few minutes. Refresh then to see how each stands."
    end
  end
end
