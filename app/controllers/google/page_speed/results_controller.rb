# encoding: UTF-8

module Google
  module PageSpeed
    class ResultsController < ApplicationController
      SEARCH_FIELDS = [
        Filtering::Contains.new(
          :q,
          field: :url,
          label: "URL contains",
          placeholder: "e.g. /post/ or css-grid"
        ),
        Filtering::DateRange.new(:tested, field: :fetched_at, label: "Tested")
      ].freeze
      DEVICE_TABS = Filtering::Tabs.new(
        :device,
        field: :strategy,
        label: "Filter by device",
        choices: {
          "mobile" => ["Mobile", "mobile"],
          "desktop" => ["Desktop", "desktop"]
        }
      )
      LIST_LAYOUT = "page_speed"

      def index
        @layout = list_layout
        @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
        @sorting = @layout.sorting(params, tiebreaker: :url)
        results = @sorting.apply(@filtering.apply(Result.all))

        respond_to do |format|
          format.html do
            @pagination = @layout.pagination(results, params)
            @results = @pagination.records
            @tab_counts = @filtering.tab_counts(Result.all)
            # Searched but not narrowed to a device, since both devices are compared.
            @device_gaps = Result.device_gaps(@filtering.searched(Result.all))
            @lcp_pairs = Result.lcp_pairs(@filtering.searched(Result.all))
            @category_averages = Result.category_averages(@filtering.searched(Result.all))
            @weakest = Result.weakest(@filtering.searched(Result.all))
            @regressions = ResultHistory.regressions(@filtering.searched(ResultHistory.all))
          end
          format.csv do
            send_csv Result.to_csv(results),
                     filename: "pagespeed-#{Date.current.iso8601}.csv"
          end
        end
      end

      def sync
        SyncRequest.enqueue("page_speed", limit: SyncService::DEFAULT_LIMIT)
        redirect_to google_page_speed_results_path,
                    notice: "Testing the #{SyncService::DEFAULT_LIMIT} least recently tested pages in the background. This takes about an hour."
      end
    end
  end
end
