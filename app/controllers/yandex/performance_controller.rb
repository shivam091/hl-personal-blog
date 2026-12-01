# encoding: UTF-8

module Yandex
  class PerformanceController < ApplicationController
    include DailyReport
    include EnginePerformance

    # So pages and queries starting later than Days isn't read as a gap in
    # the sync.
    KEPT_NOTE = "Days stay here once synced, though Yandex gives only the last two weeks."
    WINDOW_NOTE = "#{KEPT_NOTE} Those it had already dropped by the first sync are here only for pages asked about under Older data."

    # So a country or page missing here isn't read as one Yandex never showed.
    COUNTRIES_NOTE = "#{KEPT_NOTE} Those it had already dropped by the first sync aren't here. It has to be asked for each country by name, so only these are: " \
      "#{PerformanceSyncService::COUNTRIES.keys.map { |code| CountryCodes.names(code).first }.sort.to_sentence}."
    QUERY_PAGES_NOTE = "#{WINDOW_NOTE} It gives a page's queries one page at a time, so only the " \
      "#{PerformanceSyncService::MAX_PAGES} pages shown most are asked about, and the totals are theirs alone."

    # So totals that differ a little from Yandex's own aren't read as a fault.
    ADDED_UP_NOTE = "Until it has the site's totals, these are its pages' figures added up: close to the totals, and only from two weeks " \
      "before the first sync. Later syncs replace them, except on days its totals come to less."

    # Coloured as Search Console's, so a figure reads the same on each engine.
    METRICS = [
      DailyReport::Metric.new(
        field: :clicks,
        color: "#1d4ed8",
        label: "Clicks",
        tile_label: "Total clicks",
        format: :count,
        icon: "mouse-pointer",
        row_change: true,
        hint: "How often someone clicked a link from Yandex to your site."
      ),
      DailyReport::Metric.new(
        field: :impressions,
        color: "#86198f",
        label: "Impressions",
        tile_label: "Total impressions",
        format: :count,
        icon: "eye",
        row_change: true,
        hint: "How often a link to your site was shown on Yandex."
      ),
      DailyReport::Metric.new(
        field: :ctr,
        color: "#0e8aa6",
        label: "CTR",
        tile_label: "Average CTR",
        format: :percent,
        icon: "trending-up",
        row_change: true,
        hint: "Click-through rate: clicks ÷ impressions."
      ),
      DailyReport::Metric.new(
        field: :position,
        color: "#a16207",
        label: "Average position",
        format: :position,
        icon: "bar-chart",
        lower_is_better: true,
        row_change: true,
        hint: "Where your link ranked on Yandex, where 1 is the topmost position. Averaged over impressions, so lower is better."
      )
    ].freeze
    DEMAND = DailyReport::Metric.new(
      field: :demand,
      color: "#15803d",
      label: "Demand",
      tile_label: "Total demand",
      format: :count,
      icon: "users",
      row_change: true,
      hint: "How often people searched Yandex for it, on the days the blog was shown for it."
    )

    BREAKDOWNS = {
      "pages" => DailyReport::Breakdown.new(
        key: "pages",
        label: "Pages",
        keys: [:page],
        headings: ["Page"],
        criteria: -> { Stat.pages },
        caution: WINDOW_NOTE,
        description: "Which pages came up in Yandex and were clicked, and where they ranked."
      ),
      "queries" => DailyReport::Breakdown.new(
        key: "queries",
        label: "Queries",
        keys: [:query],
        headings: ["Query"],
        criteria: -> { Stat.queries },
        caution: WINDOW_NOTE,
        metrics: [*METRICS, DEMAND],
        description: "What people searched Yandex for when the blog came up, and how often they clicked through."
      ),
      "query-pages" => DailyReport::Breakdown.new(
        key: "query-pages",
        label: "Queries + pages",
        keys: %i[query page],
        headings: %w[Query Page],
        parent: "queries",
        split_label: "By page",
        criteria: -> { Stat.query_pages },
        caution: QUERY_PAGES_NOTE,
        description: "Which queries brought up each of the blog's most shown pages in Yandex."
      ),
      "countries" => DailyReport::Breakdown.new(
        key: "countries",
        label: "Countries",
        keys: [:country],
        headings: ["Country"],
        criteria: -> { Stat.countries },
        caution: COUNTRIES_NOTE,
        description: "Where people were when the blog came up in Yandex, added up over its pages."
      ),
      "devices" => DailyReport::Breakdown.new(
        key: "devices",
        label: "Devices",
        keys: [:device],
        headings: ["Device"],
        criteria: -> { Stat.devices },
        description: "What people searched Yandex on when the blog came up."
      ),
      "days" => DailyReport::Breakdown.new(
        key: "days",
        label: "Days",
        keys: [:date],
        headings: ["Date"],
        criteria: -> { Stat.site_totals },
        default_sort: {"date" => "desc"},
        description: "The whole site's figures day by day, in Moscow time."
      )
    }.freeze
    LIST_LAYOUT = "yandex_performance"
    TABLE_FOLLOWS_TREND = true
    EXPORT_NAME = "yandex"
    SYNC_SOURCE = "Yandex Webmaster"
    SYNC_KIND = "yandex_performance"
    # Yandex gives the other breakdowns for the whole site only, so they can't
    # be searched.
    SEARCHABLE = {
      "pages" => [:path],
      "countries" => [:path],
      "queries" => [:query],
      "query-pages" => %i[path query]
    }.freeze
    SEARCH_BREAKDOWNS = {
      [:path] => "pages",
      [:query] => "queries",
      %i[path query] => "query-pages"
    }.freeze

    # Every run copies all the days Yandex still gives, so there are no
    # dates to choose.
    def sync
      SyncRequest.enqueue(SYNC_KIND)
      redirect_to url_for(action: :index, breakdown: @breakdown.key),
                  notice: "Syncing from #{SYNC_SOURCE} in the background. Refresh in a moment to see the new figures."
    end

    private

    # The site's totals can start before the two weeks a split was first copied
    # for, so an earlier day is only known to be empty if the whole site's was.
    def synced_dates(period)
      return [] if unanswerable_search

      days = period.apply(Stat.site_totals).pluck(:date, :impressions)
      first = breakdown_criteria.whole.min(:date)
      days.filter_map do |date, impressions|
        date if impressions.to_i.zero? || (first && date >= first)
      end
    end

    def unanswerable_search
      searched = %i[path query].select { |field| @filtering.values[field] }
      unknown = searched - SEARCHABLE.fetch(@breakdown.key, [])
      return if unknown.empty?

      helpers.safe_join(["#{@breakdown.label} can't be searched by #{unknown.map { |field| field == :path ? "page" : "query" }.to_sentence}. Open ",
        breakdown_link(SEARCH_BREAKDOWNS.fetch(searched)), ", or remove the search."])
    end

    def query_search(query)
      ["Search Yandex for it", "https://yandex.com/search/?#{{text: query}.to_query}"]
    end
  end
end
