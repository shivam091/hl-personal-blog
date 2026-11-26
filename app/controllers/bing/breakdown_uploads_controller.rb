# encoding: UTF-8

module Bing
  # Uploaded rather than synced, since Bing's API splits nothing by country or
  # device, and apart from Search performance's other tabs, since an export has
  # no days for a period or a comparison to read.
  class BreakdownUploadsController < ApplicationController
    include WeeklyPosition

    helper_method :unsettled_from

    BREAKDOWNS = {
      "countries" => DailyReport::Breakdown.new(
        key: "countries",
        label: "Countries",
        keys: [:label],
        headings: ["Country"],
        # Bing gives countries no position.
        metrics: PerformanceController::METRICS.first(3),
        description: "Where searchers were, by the country Bing placed them in."
      ),
      "devices" => DailyReport::Breakdown.new(
        key: "devices",
        label: "Devices",
        keys: [:label],
        headings: ["Device"],
        metrics: PerformanceController::METRICS,
        description: "Searches from desktop and mobile, which rank and get clicked differently."
      )
    }.freeze
    # So a column hidden on one of the report's tabs is hidden on all.
    LIST_LAYOUT = PerformanceController::LIST_LAYOUT
    TREND_METRICS = PerformanceController::SITE_METRICS

    class << self
      # So the tabs run in the order Google's do.
      def with_uploaded(breakdowns)
        *others, days = breakdowns
        [*others, *BREAKDOWNS.values, days]
      end
    end

    def index
      @breakdown = BREAKDOWNS.fetch(params[:breakdown])
      @layout = list_layout
      @period = @layout.period(params)
      @upload = BreakdownTotal.latest_upload(@breakdown.key)
      # Most countries have no clicks to order them by.
      sorts = {"impressions" => "desc"}.merge(
        @breakdown.metrics.to_h do |metric|
          [metric.field.to_s, metric.sort_direction]
        end,
        "label" => "asc"
      )
      @sorting = Sorting.new(
        params,
        columns: sorts,
        tiebreaker: :label,
        default: @layout.default_sort
      )
      scope = Stat.grouped(BreakdownTotal.of(@upload), by: @breakdown.keys)
      rows = @sorting.apply(scope)

      respond_to do |format|
        format.html { load_page(scope, rows) }
        format.csv do
          columns = {@breakdown.headings.first => :label}.merge(@breakdown.metrics.to_h do |metric|
            [metric.csv_header, metric.field]
          end)
          send_csv rows.to_csv(columns),
                   filename: "bing-#{@breakdown.key}#{"-#{upload_date.iso8601}" if @upload}.csv",
                   detail: "#{@breakdown.label}, last upload"
        end
      end
    end

    def create
      file = params[:file]
      unless file.respond_to?(:path)
        redirect_to upload_path,
                    alert: "Choose the CSV file Bing's Search Performance download made, then upload it." and return
      end

      export = BreakdownExport.new(file.path, file.original_filename)
      count = BreakdownTotal.record(export)
      # Either file can be uploaded from either tab, and would seem lost on the
      # other's.
      redirect_to upload_path(export.kind),
                  notice: "Uploaded #{helpers.pluralize(count, export.kind.singularize)}."
    rescue BreakdownExport::Error => error
      redirect_to upload_path, alert: error.message
    end

    private

    def upload_path(breakdown = params[:breakdown])
      bing_performance_breakdown_path(breakdown)
    end

    def upload_date
      @upload.exported_on || @upload.uploaded_at.to_date
    end

    def unsettled_from
      nil
    end

    def load_trend
      selection = DailyReport::TrendSelection.read(params, available: TREND_METRICS.map(&:field), period: @period, since: ChartGranularity::NEW_SOURCES_SINCE)
      @site_totals = site_figures(@period)
      current = trend_values(@period, selection)
      # A period from before the first synced day would read as a jump from zero.
      if @period.compare? &&
        Stat.site_totals.where(:date.lte => @period.previous.from).exists?
        @previous_site_totals = site_figures(@period.previous)
        previous = trend_values(@period.previous, selection)
      end
      figures = ->(rows) {
        selection.available.index_with do |field|
          rows.map { |row| row&.value(field) }
        end
      }
      @trend = DailyReport::Trend.new(
        dates: current.keys,
        selection: selection,
        values: figures.(current.values),
        previous_dates: previous&.keys,
        previous: (figures.(previous.values.first(current.size)) if previous)
      )
    end

    def site_figures(period)
      Stat.grouped(period.apply(Stat.site_totals), by: []).totals.merge(position: Stat.site_position(period))
    end

    # So the graph matches the Days tab's, and days not synced aren't drawn as
    # none.
    def trend_values(period, selection)
      starts = (period.from..period.to).map(&DailyReport::CHART_BUCKETS.fetch(selection.by)).uniq
      midnight = ->(date) { Time.utc(date.year, date.month, date.day) }
      rows = Stat.grouped(period.apply(Stat.site_totals), by: []).bucketed(:date, starts: starts.map(&midnight), before: midnight.(period.to + 1)).transform_keys(&:to_date)
      with_weekly_position(starts.index_with { |start| rows[start] }, period, selection.by)
    end

    def load_page(scope, rows)
      load_trend
      @pagination = @layout.pagination(rows, params)
      @rows = @pagination.records.to_a
      return unless @upload

      @upload_date = upload_date
      @totals = scope.totals
      # Bing puts nearly every country under one code, which no map can place.
      load_shares(scope.to_a) if @breakdown.key == "devices"
    end

    def load_shares(rows)
      @breakdown_charts = {
        kind: :shares,
        shares: @breakdown.metrics.first(2).map do |metric|
          [metric, rows.to_h { |row| [row[:label], row.value(metric.field)] }]
        end
      }
    end
  end
end
