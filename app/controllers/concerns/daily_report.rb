# encoding: UTF-8

module DailyReport
  extend ActiveSupport::Concern

  # Overridable per breakdown because the reports don't share one shape. A
  # split by a second dimension names its parent tab so it sits under that
  # tab rather than crowding the tabs. Weekly rows are dated the day after
  # their week, so without a week_start they'd be charted a week late.
  Breakdown = Struct.new(:key, :label, :keys, :headings, :criteria, :search, :default_sort, :metrics, :chart_metric, :merged, :note,
    :parent, :split_label, :caution, :description, :week_start, keyword_init: true) do
    def model
      criteria.call.klass
    end

    # Renamed where the merged collection's name for a figure would
    # replace one the rows already have.
    def merged_fields
      fields = merged[:fields]
      fields.is_a?(Hash) ? fields : fields.index_with(&:itself)
    end
  end

  # Some figures are better low (a search position), so the first sort
  # direction and the colour of a change both follow it. A mostly-zero
  # figure says more as a change than as a share of a total.
  Metric = Struct.new(:field, :label, :format, :icon, :lower_is_better, :hint, :row_change, :color, :tile_label, keyword_init: true) do
    def sort_direction
      lower_is_better ? "asc" : "desc"
    end

    # Durations are exported as plain seconds, so they add up in a
    # spreadsheet; the header says so.
    def csv_header
      format == :duration ? "#{label} (s)" : label
    end
  end

  # Weekdays and hours are stored as numbers, which sort in time order but
  # read slower than names.
  VALUE_LABELS = {
    day_of_week: ->(value) { Date::DAYNAMES[value.to_i] if value.to_s.match?(/\A[0-6]\z/) },
    hour: ->(value) { "#{value}:00" if value.to_s.match?(/\A\d{2}\z/) },
    hour_at: ->(value) { Google::SearchConsole::HourStat.label(value) if value.respond_to?(:in_time_zone) }
  }.freeze

  class << self
    def value_label(key, value)
      VALUE_LABELS[key]&.call(value) || value
    end
  end

  PATH_SEARCH = Filtering::Match.new(:path, field: :page_path, label: "Page", placeholder: "e.g. /post/ or css-grid")
  # Picked with the period instead, so they aren't matched as text.
  TEXTLESS_KEYS = %i[date hour_at].freeze
  # The table caps its ticked rows at the lines the chart can tell apart.
  CHART_ROWS = BreakdownChart::ROWS

  # Weeks start on Sunday, as Search Console's do, so a week here is the week there.
  CHART_BUCKETS = ChartGranularity.buckets(:sunday)

  # The period compared with is read bucket for bucket against this one,
  # so its line runs under the same dates.
  # Figures stored by the hour fit none of the buckets that can be picked.
  # A week starting on no usual day would be misread from its first day alone.
  Trend = Struct.new(:dates, :values, :previous, :previous_dates, :selection, :per, :week_spans, keyword_init: true) do
    def per
      self[:per] || selection.by
    end
  end

  # Kept in the URL, so sorting, paging or another period doesn't lose
  # what's charted. In the tiles' order however they were ticked, so one
  # choice has one URL.
  TrendSelection = Struct.new(:fields, :by, :available, :least, :opening, keyword_init: true) do
    class << self
      def read(params, available:, period: nil, least: "day", since: nil)
        asked = params[:trend].to_s.split(",")
        fields = params[:trend].nil? ? available.first(2) : available.select { |field| asked.include?(field.to_s) }
        new(fields: fields, by: ChartGranularity.clamp(params[:trend_by], period, least: least, since: since),
          available: available, least: least, opening: ChartGranularity.opening(period, least: least, since: since))
      end
    end

    def query
      {trend: (fields.join(",") unless fields == available.first(2)), trend_by: (by unless by == opening)}.compact
    end
  end

  included do
    before_action :set_breakdown
    helper_method :breakdown_query, :sync_dialog_locals, :report_metrics, :figure_metrics, :report_breakdowns, :sync_kind, :report_shares?,
                  :unanswerable_search, :empty_rows_message, :table_metrics, :table_columns, :table_follows_trend?,
                  :laid_out_metrics, :every_row_filter_column, :unsettled_from, :query_search
  end

  class_methods do
    # Every figure any breakdown shows, once, so one layout covers the
    # whole report. A breakdown's own columns stand as one, since they
    # differ from tab to tab and name each row.
    def layout_columns
      metrics = [*self::METRICS, *self::BREAKDOWNS.values.flat_map { |breakdown| Array(breakdown.metrics) }].uniq(&:field)
      {"breakdown" => {label: "Breakdown", required: true}}
        .merge(metrics.to_h { |metric| [metric.field.to_s, {label: metric.label, sort: metric.sort_direction, align: "right"}] })
    end
  end

  def index
    load_report

    respond_to do |format|
      format.html { load_page }
      format.csv do
        daily = params[:export] == "daily"
        send_csv daily ? @filtered.klass.to_csv(@filtered.order(date: :desc)) : @rows_scope.to_csv(export_columns, export_comparison),
          filename: "#{self.class::EXPORT_NAME}-#{@breakdown.key}#{"-daily" if daily}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
          detail: "#{@breakdown.label}#{", day by day" if daily}, #{@period}"
      end
    end
  end

  def sync
    @sync_range = Google::SyncRange.new(params.expect(google_sync_range: %i[from to]).merge(earliest: sync_earliest))

    if @sync_range.valid?
      SyncRequest.enqueue(sync_kind, from_date: @sync_range.from, to_date: @sync_range.to)
      redirect_to url_for(action: :index),
        notice: "Syncing #{helpers.pluralize(@sync_range.days, "day")} (#{l(@sync_range.from)} to #{l(@sync_range.to)}) " \
          "from #{self.class::SYNC_SOURCE} in the background. Refresh in a moment to see the new figures."
    else
      respond_to do |format|
        # Only the dialog is redrawn, so the report behind it stays exactly
        # as it was while the dates are fixed.
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace("sync-dialog", partial: "shared/sync_dialog", locals: sync_dialog_locals),
            status: :unprocessable_content
        end
        format.html do
          load_report
          load_page
          render :index, status: :unprocessable_content
        end
      end
    end
  end

  private

  def report_metrics
    @breakdown.metrics || self.class::METRICS
  end

  def figure_metrics
    report_metrics
  end

  def sync_kind
    self.class::SYNC_KIND
  end

  def report_breakdowns
    self.class::BREAKDOWNS.values
  end

  # Only the figures ticked on the trend, as in Search Console, where the
  # table follows the chart; every figure while none is ticked, so the
  # table never goes empty.
  def table_metrics
    metrics = laid_out_metrics
    return metrics unless table_follows_trend? && @trend_selection.fields.any?

    metrics.select { |metric| !metric.color || @trend_selection.fields.include?(metric.field) }
  end

  def table_follows_trend?
    @trend_selection.present? && self.class.const_defined?(:TABLE_FOLLOWS_TREND) && self.class::TABLE_FOLLOWS_TREND
  end

  # The figures in the saved order, less the hidden ones; a figure this
  # breakdown doesn't have is skipped rather than drawn empty. Until one
  # is saved, each breakdown keeps its own order.
  def laid_out_metrics
    return report_metrics unless @layout&.customized?

    metrics = report_metrics.index_by { |metric| metric.field.to_s }
    @layout.visible_columns.filter_map { |column| metrics[column.key] }
  end

  def table_columns(metrics = table_metrics)
    return [:breakdown, *metrics] unless @layout&.customized?

    before = @layout.visible_columns.take_while { |column| column.key != "breakdown" }.map(&:key)
    leading, trailing = metrics.partition { |metric| before.include?(metric.field.to_s) }
    [*leading, :breakdown, *trailing]
  end

  # A share only means something for counts that add up to the total,
  # which not every report's figures do.
  def report_shares?
    self.class.const_defined?(:SHOW_SHARES) && self.class::SHOW_SHARES
  end

  # So one page can be followed from its totals to its queries or
  # countries; other searches belong to the breakdown they were made in.
  def breakdown_query
    {**@period.query, **(@filtering.tabs ? {@filtering.tabs.name => @filtering.tab} : {}), **@filtering.query_for(shared_search_fields),
     **(@trend&.selection&.query || {})}.compact
  end

  # So a search the stored figures can't answer says why, rather than
  # reading as one with no results.
  def unanswerable_search
    return unless @filtering.values[:path] && @breakdown.model.try(:per_page?) == false

    "#{@breakdown.label} is stored for the whole site only, not by page. Remove the page search."
  end

  # Otherwise a split couldn't be reached: it has no tab of its own, and its
  # select goes with the table when a search can't be answered.
  def breakdown_link(key)
    helpers.link_to(self.class::BREAKDOWNS.fetch(key).label, url_for(action: :index, breakdown: key, **breakdown_query, only_path: true),
      class: "font-medium text-slate-900 underline")
  end

  def unsettled_from
    nil
  end

  # On the engine the figures came from, so a query opens the results it
  # was counted in.
  def query_search(query)
    ["Search Google for it", "https://www.google.com/search?#{{q: query}.to_query}"]
  end

  # So a breakdown the source never fills says why, rather than reading as
  # an unsynced one.
  def empty_rows_message
    nil
  end

  # Kept on switching breakdowns, since they mean the same on each; a
  # breakdown's own search wouldn't.
  def shared_search_fields
    [PATH_SEARCH]
  end

  # So an unknown breakdown is a 404 rather than a 500.
  def set_breakdown
    @breakdown = self.class::BREAKDOWNS[params[:breakdown]]
    raise ActionController::RoutingError, "No #{params[:breakdown]} breakdown" unless @breakdown
  end

  def sync_dialog_locals
    {sync_range: @sync_range, url: url_for(action: :sync, only_path: true), source: self.class::SYNC_SOURCE}
  end

  def load_report
    @layout = list_layout
    @period = @layout ? @layout.period(params) : Period.new(params)
    @filtering = Filtering.new(params, fields: [*shared_search_fields, *@breakdown.search], tabs: tabs)
    # Figures are what's being compared, so they sort first; a breakdown's
    # own fields sort alphabetically.
    sorts = report_metrics.to_h { |metric| [metric.field.to_s, metric.sort_direction] }
      .merge(@breakdown.keys.to_h { |key| [key.to_s, "asc"] })
    sorts = @breakdown.default_sort.merge(sorts.except(*@breakdown.default_sort.keys)) if @breakdown.default_sort
    @sorting = Sorting.new(params, columns: sorts, tiebreaker: @breakdown.keys, default: @layout&.default_sort)
    @filtered = @filtering.apply(@period.apply(breakdown_criteria))
    # Before the row filter, which offers only the figures the table
    # shows, and the table follows the trend.
    @trend_selection = trend_selection
    @row_filter = RowFilter.new(params, columns: row_filter_columns)
    # Kept whole for what's only true of every row, such as a share.
    @all_rows_scope = @sorting.apply(@filtered.klass.grouped(@filtered, by: @breakdown.keys))
    @rows_scope = @all_rows_scope.having(@row_filter.selector)
    @merged = merged_figures(@period) if @breakdown.merged
    @rows_scope = LoadedRows.new(sort_rows(merge_figures(@rows_scope))) if @merged
  end

  # Only the figures the table shows, so a filter never hides rows by a
  # number that isn't shown. A merged figure is joined on after the
  # database has grouped the rows, so it can't be matched there.
  def row_filter_columns
    texts = @breakdown.keys.zip(@breakdown.headings).reject { |key, _| TEXTLESS_KEYS.include?(key) }.map do |key, heading|
      RowFilter::Column.new(field: key, label: heading, kind: :text, **row_filter_names(key))
    end
    texts + row_filter_numbers(table_metrics)
  end

  def row_filter_numbers(metrics)
    merged = @breakdown.merged ? @breakdown.merged_fields.keys.map(&:to_s) : []
    metrics.reject { |metric| merged.include?(metric.field.to_s) }.map do |metric|
      RowFilter::Column.new(field: metric.field, label: metric.label, kind: :number, format: metric.format)
    end
  end

  # So a figure ticked in the browser can be filtered by without a request.
  def every_row_filter_column
    @row_filter.columns.select { |column| column.kind == :text } + row_filter_numbers(laid_out_metrics)
  end

  # Countries are stored as codes but read by name.
  def row_filter_names(key)
    return {} unless key == :country

    {candidates: -> { @filtered.distinct(:country).compact }, names: ->(code) { [code, *CountryCodes.names(code)] }}
  end

  def load_page
    @pagination = @layout ? @layout.pagination(@rows_scope, params) : Pagination.new(@rows_scope, params)
    # Loaded once, since a grouped scope re-runs its aggregation each time it's read.
    @rows = @pagination.records.to_a
    @totals = totals_for(@period)
    @totals = @totals.merge(@merged[:total]) if @merged
    # Not with a period from before the first sync, which would read as a
    # jump from zero.
    if @period.compare? && @filtered.klass.where(:date.lte => @period.previous.from).exists?
      @previous_totals = previous_totals
      @previous_rows = previous_rows
    end
    @tab_counts = tab_counts(@filtering.searched(@period.apply(breakdown_criteria))) if tabs
    @chart = load_chart(chart_metric, BreakdownChart::Plotting.read(params, width: @breakdown.keys.size, period: @period, since: charted_since)) if chart_metric && @pagination.total_count.positive?
    @trend = load_trend(@trend_selection) if @trend_selection
    @sync_range ||= Google::SyncRange.new({from: sync_from, earliest: sync_earliest}.compact)
  end

  def breakdown_criteria
    @breakdown.criteria.call
  end

  def previous_totals
    totals = totals_for(@period.previous)
    return totals unless @breakdown.merged

    @previous_merged = merged_figures(@period.previous)
    totals.merge(@previous_merged[:total])
  end

  # Searched the same way as the rows they join, so a page's figures are
  # for the same days and pages.
  def merged_figures(period)
    keys = @breakdown.keys
    fields = @breakdown.merged_fields
    criteria = @filtering.apply(period.apply(@breakdown.merged[:criteria].call))
    grouped = criteria.klass.grouped(criteria, by: keys)
    totals = grouped.totals
    {rows: grouped.to_h { |row| [keys.map { |key| row[key] }, fields.transform_values { |field| row.value(field) }] },
     total: fields.transform_values { |field| totals.value(field) }}
  end

  # Only for this page's rows, since the rest aren't shown.
  def previous_rows
    keys = @breakdown.keys
    shown = @rows.map { |row| keys.map { |key| row[key] } }
    return {} if shown.empty?

    criteria = previous_rows_criteria(@period.previous).any_of(*shown.map { |values| keys.zip(values).to_h })
    criteria.klass.grouped(criteria, by: keys).to_h do |row|
      values = keys.map { |key| row[key] }
      row = row.merge(@previous_merged[:rows].fetch(values) { @breakdown.merged_fields.keys.index_with(0) }) if @previous_merged
      [values, row]
    end
  end

  def previous_rows_criteria(period)
    totals_criteria(period)
  end

  # A row the merged collection has nothing for had none of those figures.
  def merge_figures(rows)
    rows.map do |row|
      values = @breakdown.keys.map { |key| row[key] }
      row = row.merge(@merged[:rows].fetch(values) { @breakdown.merged_fields.keys.index_with(0) }) if @merged
      row
    end
  end

  # Sorted again here, since the database sorted by the summed figures.
  def sort_rows(rows)
    column = @sorting.column
    tiebreakers = Array(@sorting.tiebreaker)
    rows.sort do |a, b|
      order = (a.value(column) <=> b.value(column)) || 0
      order = -order if @sorting.direction == "desc"
      order.nonzero? || tiebreakers.lazy.map { |key| (a.value(key) <=> b.value(key)) || 0 }.find(&:nonzero?) || 0
    end
  end

  def totals_for(period)
    criteria = totals_criteria(period)
    criteria.klass.grouped(criteria, by: @breakdown.keys).totals
  end

  def totals_criteria(period)
    @filtering.apply(period.apply(breakdown_criteria))
  end

  # Every row rather than a page of them, and only where the page would
  # have shown a change.
  def export_comparison
    return {} unless @period.compare? && @filtered.klass.where(:date.lte => @period.previous.from).exists?

    @rows = @rows_scope.to_a
    previous_totals
    previous = previous_rows
    previous ? {previous: previous, keys: @breakdown.keys, changing: figure_metrics.map(&:field)} : {}
  end

  def export_columns
    @breakdown.headings.zip(@breakdown.keys).to_h.merge(figure_metrics.to_h { |metric| [metric.csv_header, metric.field] })
  end

  def chart_metric
    field = @breakdown.chart_metric || (self.class::CHART_METRIC if self.class.const_defined?(:CHART_METRIC))
    report_metrics.find { |metric| metric.field == field } if field
  end

  # Unless rows are ticked, the leading rows by the charted figure whatever
  # the table is sorted by, so the charts don't change with a click on a
  # column. A day with no rows at all is left out rather than drawn as
  # zero, since it may not have been synced.
  def load_chart(metric, plotting)
    keys = @breakdown.keys
    field = metric.field
    model = @breakdown.model
    matching = ->(rows) { @filtered.any_of(*rows.map { |values| keys.zip(values).to_h }) }
    top =
      if plotting.rows&.empty? then []
      else
        # Ticked rows stay charted, since they were picked on purpose.
        scope = plotting.rows ? matching.(plotting.rows) : @filtered
        model.grouped(scope, by: keys).having(plotting.rows ? {} : @row_filter.selector).order({field => :desc, **keys.to_h { |key| [key, :asc] }}).limit(CHART_ROWS).to_a
      end
    tops = top.map { |row| keys.map { |key| row[key] } }
    daily = tops.empty? ? {} : model.grouped(matching.(tops), by: [:date, *keys])
      .to_h { |row| [[row[:date].to_date, *keys.map { |key| row[key] }], row.value(field)] }
    total = model.grouped(@filtered, by: [:date]).to_h { |row| [row[:date].to_date, row.value(field)] }
    dates = (@period.from..@period.to).to_a
    buckets = dates.each_index.group_by { |index| CHART_BUCKETS.fetch(plotting.by).(dates[index]) }
    # A week or month with no stored day at all stays a gap, like a day.
    bucketed = ->(values) { buckets.values.map { |indexes| values.values_at(*indexes).compact.then { |known| known.sum if known.any? } } }

    before = chart_before(metric, plotting, tops) if @previous_totals && @previous_rows
    BreakdownChart.new(metric: metric, dates: buckets.keys, total: bucketed.(dates.map { |date| total[date] }), plotting: plotting,
      previous_total: before&.fetch(:total), previous_name: before && @period.previous.to_s,
      rows: top.zip(tops).map do |row, values|
        BreakdownChart::Row.new(
          values: values,
          label: keys.zip(values).map { |key, value| DailyReport.value_label(key, value.presence || "(not set)") }.join(" · "),
          value: row.value(field),
          daily: bucketed.(dates.map { |date| total.key?(date) ? daily.fetch([date, *values], 0) : nil }),
          previous_value: before&.dig(:values, values),
          previous_daily: before&.dig(:daily, values)
        )
      end)
  end

  # The same rows over the period compared with, bucketed as the chart is
  # and cut to its length, so each line can be read against its own past
  # as the trend's are. Only where the table has a change to show, and for
  # stored figures, as the chart itself is.
  def chart_before(metric, plotting, tops)
    keys = @breakdown.keys
    field = metric.field
    model = @breakdown.model
    prior = @period.previous
    scope = previous_rows_criteria(prior)
    matching = tops.empty? ? nil : scope.any_of(*tops.map { |values| keys.zip(values).to_h })
    daily = matching ? model.grouped(matching, by: [:date, *keys]).to_h { |row| [[row[:date].to_date, *keys.map { |key| row[key] }], row.value(field)] } : {}
    values = matching ? model.grouped(matching, by: keys).to_h { |row| [keys.map { |key| row[key] }, row.value(field)] } : {}
    total = model.grouped(scope, by: [:date]).to_h { |row| [row[:date].to_date, row.value(field)] }
    dates = (prior.from..prior.to).to_a
    buckets = dates.each_index.group_by { |index| CHART_BUCKETS.fetch(plotting.by).(dates[index]) }
    size = (@period.from..@period.to).map { |date| CHART_BUCKETS.fetch(plotting.by).(date) }.uniq.size
    bucketed = ->(series) { buckets.values.map { |indexes| series.values_at(*indexes).compact.then { |known| known.sum if known.any? } }.first(size) }
    {
      total: bucketed.(dates.map { |date| total[date] }),
      values: values,
      daily: tops.to_h { |row| [row, bucketed.(dates.map { |date| total.key?(date) ? daily.fetch([date, *row], 0) : nil })] }
    }
  end

  # Read from the totals' rows, so the lines add up to the totals. The
  # period compared with only once it was synced, as for the totals.
  def trend_selection
    fields = report_metrics.select(&:color).map(&:field)
    TrendSelection.read(params, available: fields, period: @period, least: @breakdown.week_start ? "week" : "day", since: charted_since) if fields.any?
  end

  # So a source younger than the period doesn't open on a single bar.
  def charted_since
  end

  def load_trend(selection)
    current = trend_values(@period, selection)
    previous = trend_values(@period.previous, selection) if @previous_totals
    Trend.new(
      dates: current.keys,
      selection: selection,
      week_spans: @breakdown.week_start.present? && selection.by == "week",
      previous_dates: previous&.keys,
      values: selection.available.index_with { |field| current.values.map { |row| row&.value(field) } },
      previous: (selection.available.index_with { |field| previous.values.map { |row| row&.value(field) }.first(current.size) } if previous)
    )
  end

  # Days known to be synced, since most sources give a split no row for a
  # day it had nothing on, which would otherwise read as one not synced.
  def synced_dates(_period)
    []
  end

  # Nil rather than zero where nothing was stored, unless the day is known
  # to be synced.
  def trend_values(period, selection)
    return weekly_trend_values(period, selection) if @breakdown.week_start

    bucket = CHART_BUCKETS.fetch(selection.by)
    starts = (period.from..period.to).map(&bucket).uniq
    criteria = totals_criteria(period)
    grouped = criteria.klass.grouped(criteria, by: [])
    rows = grouped
             .bucketed(:date, starts: starts.map { |date| utc(date) }, before: utc(period.to + 1))
             .transform_keys(&:to_date)
    synced = synced_dates(period).to_set { |date| bucket.(date.to_date) }
    starts.index_with { |start| rows[start] || (grouped.zero if synced.include?(start)) }
  end

  # A row's date is the first day of the next week, so going by it would put
  # the figures a week late. A week still running has no row yet, and would
  # be drawn as missing.
  def weekly_trend_values(period, selection)
    week_start = @breakdown.week_start
    bucket = ChartGranularity.buckets(week_start).fetch(selection.by)
    starts = (period.from..period.to).select { |date| date.public_send(:"#{week_start}?") }.map { |date| bucket.(date - 1) }.uniq
    return {} if starts.empty?

    criteria = totals_criteria(period)
    grouped = criteria.klass.grouped(criteria, by: [])
    rows = grouped
             .bucketed(:date, starts: starts.map { |date| utc(date + 1) }, before: utc(period.to + 1))
             .transform_keys { |date| date.to_date - 1 }
    synced = synced_dates(period).to_set { |date| bucket.(date.to_date - 1) }
    starts.index_with { |start| rows[start] || (grouped.zero if synced.include?(start)) }
  end

  # Days are stored as midnight UTC, so that's where a bucket is cut.
  def utc(date)
    Time.utc(date.year, date.month, date.day)
  end

  def tabs
    self.class::TABS if self.class.const_defined?(:TABS)
  end

  def sync_earliest
    nil
  end

  # Days before the first unsettled one can't change any more, so fetching
  # them again by default would only spend quota.
  def sync_from
    [unsettled_from, sync_earliest].compact.max if unsettled_from
  end
end
