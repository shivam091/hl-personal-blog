# encoding: UTF-8

module Yandex
  class PerformanceController < ApplicationController
    include Google::DailyReport

    # So pages and queries starting later than Days isn't read as a gap in
    # the sync.
    WINDOW_NOTE = "Yandex gives pages and queries for the last two weeks only, so there are none here from more than two weeks before the first sync."

    # So a country or page missing here isn't read as one Yandex never showed.
    COUNTRIES_NOTE = "#{WINDOW_NOTE} It has to be asked for each country by name, so only these are: " \
      "#{PerformanceSyncService::COUNTRIES.keys.map { |code| CountryCodes.names(code).first }.sort.to_sentence}."
    QUERY_PAGES_NOTE = "#{WINDOW_NOTE} It gives a page's queries one page at a time, so only the " \
      "#{PerformanceSyncService::MAX_PAGES} pages shown most are asked about, and the totals are theirs alone."

    # Coloured as Search Console's, so a figure reads the same on each engine.
    METRICS = [
      Google::DailyReport::Metric.new(field: :clicks, color: "#1d4ed8", label: "Clicks", tile_label: "Total clicks", format: :count, icon: "mouse-pointer",
        row_change: true, hint: "How often someone clicked a link from Yandex to your site."),
      Google::DailyReport::Metric.new(field: :impressions, color: "#86198f", label: "Impressions", tile_label: "Total impressions", format: :count,
        icon: "eye", row_change: true, hint: "How often a link to your site was shown on Yandex."),
      Google::DailyReport::Metric.new(field: :ctr, color: "#0e8aa6", label: "CTR", tile_label: "Average CTR", format: :percent, icon: "trending-up",
        row_change: true, hint: "Click-through rate: clicks ÷ impressions."),
      Google::DailyReport::Metric.new(field: :position, color: "#a16207", label: "Average position", format: :position, icon: "bar-chart",
        lower_is_better: true, row_change: true,
        hint: "Where your link ranked on Yandex, where 1 is the topmost position. Averaged over impressions, so lower is better.")
    ].freeze
    DEMAND = Google::DailyReport::Metric.new(field: :demand, color: "#15803d", label: "Demand", tile_label: "Total demand", format: :count, icon: "users",
      row_change: true, hint: "How often people searched Yandex for it, on the days the blog was shown for it.")

    BREAKDOWNS = {
      "pages" => Google::DailyReport::Breakdown.new(key: "pages", label: "Pages", keys: [:page], headings: ["Page"], criteria: -> { Stat.pages },
        caution: WINDOW_NOTE, description: "Which pages came up in Yandex and were clicked, and where they ranked."),
      "queries" => Google::DailyReport::Breakdown.new(key: "queries", label: "Queries", keys: [:query], headings: ["Query"], criteria: -> { Stat.queries },
        caution: WINDOW_NOTE, metrics: [*METRICS, DEMAND],
        description: "What people searched Yandex for when the blog came up, and how often they clicked through."),
      "query_pages" => Google::DailyReport::Breakdown.new(key: "query_pages", label: "Query pages", keys: %i[query page], headings: %w[Query Page],
        criteria: -> { Stat.query_pages }, caution: QUERY_PAGES_NOTE,
        description: "Which queries brought up each of the blog's most shown pages in Yandex."),
      "countries" => Google::DailyReport::Breakdown.new(key: "countries", label: "Countries", keys: [:country], headings: ["Country"],
        criteria: -> { Stat.countries }, caution: COUNTRIES_NOTE,
        description: "Where people were when the blog came up in Yandex, added up over its pages."),
      "devices" => Google::DailyReport::Breakdown.new(key: "devices", label: "Devices", keys: [:device], headings: ["Device"],
        criteria: -> { Stat.devices }, description: "What people searched Yandex on when the blog came up."),
      "days" => Google::DailyReport::Breakdown.new(key: "days", label: "Days", keys: [:date], headings: ["Date"], criteria: -> { Stat.site_totals },
        default_sort: {"date" => "desc"}, description: "The whole site's figures day by day, in Moscow time.")
    }.freeze
    LIST_LAYOUT = "yandex_performance"
    TABLE_FOLLOWS_TREND = true
    EXPORT_NAME = "yandex"
    SYNC_SOURCE = "Yandex Webmaster"
    SYNC_KIND = "yandex_performance"
    # The searches each breakdown's figures can answer; the rest are stored
    # for the whole site only.
    SEARCHABLE = {"pages" => [:path], "countries" => [:path], "queries" => [:query], "query_pages" => %i[path query]}.freeze
    SEARCH_BREAKDOWNS = {[:path] => "pages", [:query] => "queries", %i[path query] => "query_pages"}.freeze

    # Every run copies all the days Yandex still gives, so there are no
    # dates to choose.
    def sync
      SyncRequest.enqueue(SYNC_KIND)
      redirect_to url_for(action: :index, breakdown: @breakdown.key),
        notice: "Syncing from #{SYNC_SOURCE} in the background. Refresh in a moment to see the new figures."
    end

    private

    def shared_search_fields
      @shared_search_fields ||= [
        Google::DailyReport::PATH_SEARCH,
        Filtering::Match.new(:query, field: :query, label: "Query", placeholder: "e.g. css grid")
      ]
    end

    def unanswerable_search
      searched = %i[path query].select { |field| @filtering.values[field] }
      unknown = searched - SEARCHABLE.fetch(@breakdown.key, [])
      return if unknown.empty?

      "#{@breakdown.label} can't be searched by #{unknown.map { |field| field == :path ? "page" : "query" }.to_sentence}. " \
        "Open #{BREAKDOWNS.fetch(SEARCH_BREAKDOWNS.fetch(searched)).label}, or remove the search."
    end

    def breakdown_criteria
      criteria = super
      unanswerable_search ? criteria.where(:_id.in => []) : criteria
    end

    # A day has no counterpart in the period before, so it has no change to show.
    def previous_rows
      super unless @breakdown.key == "days"
    end

    def query_search(query)
      ["Search Yandex for it", "https://yandex.com/search/?#{{text: query}.to_query}"]
    end
  end
end
