# encoding: UTF-8

module Google
  module SearchConsole
    class ImagesController < ApplicationController
      SEARCH_FIELDS = [
        Filtering::Contains.new(
          :q,
          field: :url,
          label: "Image or page contains",
          placeholder: "e.g. /tutorial/ or .webp"
        )
      ].freeze
      # Methods of a row rather than query values, as rows are put together
      # from three collections.
      TABS = Filtering::Tabs.new(
        :status,
        field: :status,
        label: "Filter by status",
        choices: {
          "shown" => ["Shown in image search", :shown?],
          "not_shown" => ["Not shown", ->(row) { !row.shown? }],
          "page_not_indexed" => ["Page not indexed", :page_not_indexed?]
        }
      )
      LIST_LAYOUT = "images"

      def index
        @layout = list_layout
        @period = @layout.period(params)
        @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
        @sorting = @layout.sorting(params)
        @image_search = ImageSearch.new(@period)
        searched = @image_search.rows.select do |row|
          @filtering.values[:q].nil? || row.matches?(@filtering.values[:q])
        end
        rows = sorted(in_tab(searched, @filtering.tab))

        respond_to do |format|
          format.html do
            @tab_counts = TABS.options.to_h do |_label, key|
              [key, in_tab(searched, key).size]
            end
            @totals = ImageSearch.totals(rows, :impressions, :clicks)
            @totals_before = ImageSearch.totals(rows, :impressions_before, :clicks_before) if @image_search.compared?
            @pagination = @layout.pagination(LoadedRows.new(rows), params)
            @rows = @pagination.records
          end
          format.csv do
            send_csv ImageSearch.to_csv(rows),
                     filename: "image-search-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                     detail: ["Image search", @period, *@filtering.chips.map(&:first)].join(", ")
          end
        end
      end

      private

      def in_tab(rows, key)
        key ? rows.select(&TABS.choices.fetch(key).last) : rows
      end

      def sorted(rows)
        @sorting.sort_rows(rows, tiebreak: ->(row) { row.image.url }) do |row, column|
          case column
          when "page_coverage" then row.inspection&.coverage_state
          when "page_last_crawled" then row.inspection&.last_crawled_at
          when "page" then row.page_path
          else row.public_send(column)
          end
        end
      end
    end
  end
end
