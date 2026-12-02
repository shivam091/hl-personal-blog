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
      Filtering::DateRange.new(
        :indexed,
        field: :indexed_at,
        label: "Index processed"
      ),
      Filtering::DateRange.new(
        :first_indexed,
        field: :first_indexed_at,
        label: "First seen indexed"
      )
    ].freeze
    # Without a field, so a page that has left the index can be listed
    # beside the states Seznam gives.
    STATE_TABS = Filtering::Tabs.new(
      :state,
      field: nil,
      label: "Filter by state",
      choices: UrlStatus::STATES.to_h do |state, label|
        [state, [label, {state: state}]]
      end.merge(
        "dropped" => [
          "Dropped from the index",
          {
            :first_indexed_at.ne => nil,
            :state.ne => "indexed"
          }
        ]
      )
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
          # Searched but not narrowed to a state, so the states can be
          # compared.
          @standing = UrlStanding.new(@filtering.searched(UrlStatus.all))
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
