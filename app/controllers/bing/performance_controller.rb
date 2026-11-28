# encoding: UTF-8

module Bing
  class PerformanceController < ApplicationController
    include Google::DailyReport

    # So pages and queries lagging Days by up to a week isn't read as a drop.
    WEEKLY_NOTE = "Bing refreshes pages and queries once a week and the site's daily totals every day, " \
      "so the last few days can be missing here while Days already has them."

    # Coloured as Search Console's, so a figure reads the same on both.
    METRICS = [
      Google::DailyReport::Metric.new(field: :clicks, color: "#1d4ed8", label: "Clicks", tile_label: "Total clicks", format: :count, icon: "mouse-pointer",
        row_change: true, hint: "How often someone clicked a link from Bing to your site."),
      Google::DailyReport::Metric.new(field: :impressions, color: "#86198f", label: "Impressions", tile_label: "Total impressions", format: :count,
        icon: "eye", row_change: true, hint: "How often someone saw a link to your site on Bing."),
      Google::DailyReport::Metric.new(field: :ctr, color: "#0e8aa6", label: "CTR", tile_label: "Average CTR", format: :percent, icon: "trending-up",
        row_change: true, hint: "Click-through rate: clicks ÷ impressions."),
      Google::DailyReport::Metric.new(field: :position, color: "#a16207", label: "Average position", format: :position, icon: "bar-chart",
        lower_is_better: true, row_change: true,
        hint: "Where your link ranked on Bing, where 1 is the topmost position. Averaged over impressions, so lower is better.")
    ].freeze

    # So a query or page missing here isn't read as one Bing never showed.
    TOP_NOTE = "Bing gives this a query or page at a time, so only the site's top #{QueryDetailSyncService::MAX_QUERIES} queries and " \
      "#{QueryDetailSyncService::MAX_PAGES} pages by impressions over the last 90 days are asked about, and the totals are theirs alone. " \
      "Bing refreshes it once a week."

    BREAKDOWNS = {
      "pages" => Google::DailyReport::Breakdown.new(key: "pages", label: "Pages", keys: [:page], headings: ["Page"], criteria: -> { Stat.pages },
        caution: WEEKLY_NOTE, description: "Which pages came up in Bing and were clicked, and where they ranked."),
      "queries" => Google::DailyReport::Breakdown.new(key: "queries", label: "Queries", keys: [:query], headings: ["Query"], criteria: -> { Stat.queries },
        caution: WEEKLY_NOTE, description: "What people searched Bing for when the blog came up, and how often they clicked through."),
      "query_pages" => Google::DailyReport::Breakdown.new(key: "query_pages", label: "Query pages", keys: %i[query page], headings: %w[Query Page],
        criteria: -> { QueryPageStat.all }, caution: TOP_NOTE,
        description: "Which pages each top query brought up in Bing, and which queries each top page came up for."),
      "days" => Google::DailyReport::Breakdown.new(key: "days", label: "Days", keys: [:date], headings: ["Date"], criteria: -> { Stat.site_totals },
        default_sort: {"date" => "desc"}, metrics: METRICS.first(3),
        description: "The whole site's figures day by day, across web, chat, news, images and videos. Bing gives these no position.")
    }.freeze
    LIST_LAYOUT = "bing_performance"
    TABLE_FOLLOWS_TREND = true
    EXPORT_NAME = "bing"
    SYNC_SOURCE = "Bing Webmaster Tools"
    SYNC_KIND = "bing_performance"
    # Bing keeps pages and queries apart, so only one report can answer each
    # search, except for the top ones it pairs up.
    SEARCH_BREAKDOWNS = {path: "pages", query: "queries"}.freeze
    PAIRED_BREAKDOWN = "query_pages"
    # Slow, as Bing answers them a query at a time, so they're queued beside
    # the performance sync rather than run inside it.
    SYNC_KINDS = [SYNC_KIND, "bing_query_details", "bing_keywords"].freeze

    before_action :load_query_details, only: :index, if: -> { @breakdown.key == "queries" }

    # Bing takes no range and returns every day it keeps, so there are no
    # dates to choose.
    def sync
      SYNC_KINDS.each { |kind| SyncRequest.enqueue(kind) }
      redirect_to url_for(action: :index, breakdown: @breakdown.key),
        notice: "Syncing from #{SYNC_SOURCE} in the background. Refresh in a moment to see the new figures; " \
                "query pages and search volume are asked a query at a time, so give those a few minutes."
    end

    private

    def shared_search_fields
      @shared_search_fields ||= [
        Google::DailyReport::PATH_SEARCH,
        Filtering::Match.new(:query, field: :query, label: "Query", placeholder: "e.g. css grid")
      ]
    end

    # Pages and queries are stored apart, and Bing pairs them only for its
    # top ones.
    def unanswerable_search
      searched = SEARCH_BREAKDOWNS.select { |field, _| @filtering.values[field] }
      return if searched.empty? || searched.values == [@breakdown.key] || @breakdown.key == PAIRED_BREAKDOWN

      if searched.size > 1
        "Bing gives pages and queries together only for its top ones. Open #{BREAKDOWNS.fetch(PAIRED_BREAKDOWN).label}, or remove one search."
      else
        field, breakdown = searched.first
        "Bing keeps #{field == :path ? "pages" : "queries"} apart from the other figures. Open #{BREAKDOWNS.fetch(breakdown).label}, or remove the search."
      end
    end

    def breakdown_criteria
      criteria = super
      unanswerable_search ? criteria.where(:_id.in => []) : criteria
    end

    # A day has no counterpart in the period before, so it has no change to show.
    def previous_rows
      super unless @breakdown.key == "days"
    end

    # Over every week Bing keeps rather than the period, since Bing answers
    # these a query at a time and takes no range.
    def load_query_details
      @query_traffic = QueryTrafficStat.grouped_totals
      @keywords = KeywordStat.latest_weeks
    end

    def query_search(query)
      ["Search Bing for it", "https://www.bing.com/search?#{{q: query}.to_query}"]
    end
  end
end
