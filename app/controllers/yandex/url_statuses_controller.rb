# encoding: UTF-8

module Yandex
  class UrlStatusesController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. /post/ or css-grid"
      ),
      Filtering::Select.new(
        :reason,
        field: :excluded_reason,
        label: "Excluded for",
        choices: UrlStatus::REASONS
      ),
      Filtering::DateRange.new(
        :crawled,
        field: :last_crawled_at,
        label: "Last crawled"
      ),
      Filtering::DateRange.new(
        :changed,
        field: :event_at,
        label: "Came or went"
      )
    ].freeze
    STATE_TABS = Filtering::Tabs.new(
      :state,
      field: :state,
      label: "Filter by state",
      choices: UrlStatus::STATES.to_h { |state, label| [state, [label, state]] }
    )
    LIST_LAYOUT = "yandex_url_statuses"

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
          @exclusions = UrlStatus.exclusions(@filtering.searched(UrlStatus.all))
        end
        format.csv do
          send_csv UrlStatus.to_csv(statuses),
                   filename: "yandex-url-status-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("yandex_url_statuses")
      redirect_to yandex_url_statuses_path,
                  notice: "Checking every page in the sitemap with Yandex in the background. Refresh in a moment to see how each stands."
    end
  end
end
