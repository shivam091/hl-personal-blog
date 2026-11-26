# encoding: UTF-8

module Bing
  class PerformanceController < ApplicationController
    include DailyReport
    include EnginePerformance
    include WeeklyPosition

    # So pages and queries lagging Days by up to a week isn't read as a drop.
    WEEKLY_NOTE = "Bing counts pages and queries by the week, each dated the Friday after it ends, and the site's daily totals every day, " \
      "so the last few days can be missing here while Days already has them."
    # So a week here covers the same days in Days: Bing's run Friday to
    # Thursday, though it dates each the Friday after.
    WEEK_START = :friday

    # Coloured as Search Console's, so a figure reads the same on both.
    METRICS = [
      DailyReport::Metric.new(
        field: :clicks,
        color: "#1d4ed8",
        label: "Clicks",
        tile_label: "Total clicks",
        format: :count,
        icon: "mouse-pointer",
        row_change: true,
        hint: "How often someone clicked a link from Bing to your site."
      ),
      DailyReport::Metric.new(
        field: :impressions,
        color: "#86198f",
        label: "Impressions",
        tile_label: "Total impressions",
        format: :count,
        icon: "eye",
        row_change: true,
        hint: "How often someone saw a link to your site on Bing."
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
        hint: "Where your link ranked on Bing, where 1 is the topmost position. Averaged over impressions, so lower is better."
      )
    ].freeze

    # Beside daily figures it would otherwise read as one.
    WEEKLY_POSITION = METRICS.last.dup.tap do |metric|
      metric.label = metric.tile_label = "Average position (weekly)"
      metric.hint = "Where the whole site ranked on Bing, from its weekly query figures, where 1 is the topmost position. " \
        "Averaged over impressions, so lower is better."
    end.freeze
    SITE_METRICS = [*METRICS.first(3), WEEKLY_POSITION].freeze
    POSITION_NOTE = "Average position (weekly) is the whole site's. Bing gives it only with its queries, a week at a time, so on the graph every day of a week " \
      "shows that week's figure, and the latest days have none until Bing adds their week."

    # So a query or page missing here isn't read as one Bing never showed.
    TOP_NOTE = "Bing gives this a query or page at a time, so only the site's top #{QueryDetailSyncService::MAX_QUERIES} queries and " \
      "#{QueryDetailSyncService::MAX_PAGES} pages by impressions over the last 90 days are asked about, and the totals are theirs alone. " \
      "Bing refreshes it once a week."

    BREAKDOWNS = {
      "pages" => DailyReport::Breakdown.new(
        key: "pages",
        label: "Pages",
        keys: [:page],
        headings: ["Page"],
        criteria: -> { Stat.pages },
        caution: WEEKLY_NOTE,
        week_start: WEEK_START,
        description: "Which pages came up in Bing and were clicked, and where they ranked."
      ),
      "queries" => DailyReport::Breakdown.new(
        key: "queries",
        label: "Queries",
        keys: [:query],
        headings: ["Query"],
        criteria: -> { Stat.queries },
        caution: WEEKLY_NOTE,
        week_start: WEEK_START,
        description: "What people searched Bing for when the blog came up, and how often they clicked through."
      ),
      "query-pages" => DailyReport::Breakdown.new(
        key: "query-pages",
        label: "Queries + pages",
        keys: %i[query page],
        headings: %w[Query Page],
        parent: "queries",
        split_label: "By page",
        criteria: -> { QueryPageStat.all },
        caution: TOP_NOTE,
        week_start: WEEK_START,
        description: "Which pages each top query brought up in Bing, and which queries each top page came up for."
      ),
      "days" => DailyReport::Breakdown.new(
        key: "days",
        label: "Days",
        keys: [:date],
        headings: ["Date"],
        criteria: -> { Stat.site_totals },
        default_sort: {"date" => "desc"},
        metrics: METRICS.first(3),
        caution: POSITION_NOTE,
        description: "The whole site's figures day by day, across web, chat, news, images and videos."
      )
    }.freeze
    LIST_LAYOUT = "bing_performance"
    TABLE_FOLLOWS_TREND = true
    EXPORT_NAME = "bing"
    SYNC_SOURCE = "Bing Webmaster Tools"
    SYNC_KIND = "bing_performance"
    # Bing keeps pages and queries apart, so only one report can answer each
    # search, except for the top ones it pairs up.
    SEARCH_BREAKDOWNS = {path: "pages", query: "queries"}.freeze
    PAIRED_BREAKDOWN = "query-pages"
    # Slow, as Bing answers them a query at a time, so they're queued beside
    # the performance sync rather than run inside it.
    SYNC_KINDS = [SYNC_KIND, "bing_query_details", "bing_keywords"].freeze

    # Bing takes no range and returns every day it keeps, so there are no
    # dates to choose.
    def sync
      SYNC_KINDS.each { |kind| SyncRequest.enqueue(kind) }
      redirect_to url_for(action: :index, breakdown: @breakdown.key),
                  notice: "Syncing from #{SYNC_SOURCE} in the background. Refresh in a moment to see the new figures; " \
                          "query pages and search volume are asked a query at a time, so give those a few minutes."
    end

    private

    def report_breakdowns
      BreakdownUploadsController.with_uploaded(super)
    end

    def trend_metrics
      days? ? SITE_METRICS : super
    end

    def totals_for(period)
      if days? && !unanswerable_search
        super.merge(position: Stat.site_position(period))
      else
        super
      end
    end

    def trend_values(period, selection)
      if days? && !unanswerable_search
        with_weekly_position(super, period, selection.by)
      else
        super
      end
    end

    def days?
      @breakdown.key == "days"
    end

    # Days come with a row each, so only weeks can be missing one. Query pages
    # are asked for apart, so weeks since the last time aren't known.
    def synced_dates(period)
      return [] if unanswerable_search || !@breakdown.week_start

      weeks = Stat.reported_weeks(period)
      return weeks unless @breakdown.key == PAIRED_BREAKDOWN

      latest = QueryPageStat.max(:date)
      latest ? weeks.select { |date| date <= latest.to_date } : []
    end

    def charted_since
      ChartGranularity::NEW_SOURCES_SINCE
    end

    # Pages and queries are stored apart, and Bing pairs them only for its
    # top ones.
    def unanswerable_search
      searched = SEARCH_BREAKDOWNS.select do |field, _|
        @filtering.values[field]
      end
      if searched.empty? ||
        searched.values == [@breakdown.key] ||
        @breakdown.key == PAIRED_BREAKDOWN
        return
      end

      if searched.size > 1
        helpers.safe_join(["Bing gives pages and queries together only for its top ones. Open ", breakdown_link(PAIRED_BREAKDOWN), ", or remove one search."])
      else
        field, breakdown = searched.first
        "Bing keeps #{field == :path ? "pages" : "queries"} apart from the other figures. Open #{BREAKDOWNS.fetch(breakdown).label}, or remove the search."
      end
    end

    def load_page
      super
      load_query_details if @breakdown.key == "queries"
    end

    # Search volume is over every week Bing keeps rather than the period,
    # since it's for judging a query, not the blog's own traffic.
    def load_query_details
      @query_traffic = @period.apply(QueryTrafficStat.all).grouped_totals
      @query_days = QueryTrafficStat.by_day(@period, queries: @query_traffic.first(QueryDetailSyncService::MAX_QUERIES).map(&:query)) if @query_traffic.any?
      @keywords = KeywordStat.latest_weeks
    end

    def query_search(query)
      ["Search Bing for it", "https://www.bing.com/search?#{{q: query}.to_query}"]
    end
  end
end
