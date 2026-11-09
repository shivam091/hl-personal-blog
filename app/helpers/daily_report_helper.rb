# encoding: UTF-8

module DailyReportHelper
  # With the trend, since the row filters only hold for the figures
  # ticked on it.
  def report_exports
    query = [@period, @filtering, @sorting, @trend&.selection, @row_filter].compact.map(&:query).reduce(:merge)
    [
      ["#{@breakdown.label} totals", url_for(action: :index, format: :csv, **query),
        "One row per #{@breakdown.headings.join(" and ").downcase}, added up over the period, as listed here"],
      ["Daily rows", url_for(action: :index, format: :csv, export: "daily", **query),
        "Every stored row in the period, a day at a time"]
    ]
  end

  # The unsplit tab comes first so a split can be undone where it was picked.
  def breakdown_splits
    breakdowns = report_breakdowns
    tab = breakdowns.find { |breakdown| breakdown.key == @breakdown.parent } ||
            @breakdown
    splits = breakdowns.select { |breakdown| breakdown.parent == tab.key }
    [tab, *splits] if splits.any?
  end

  def split_select(splits)
    options = splits.map do |breakdown|
      [breakdown.split_label || "No split", url_for(action: :index, breakdown: breakdown.key, **breakdown_query)]
    end
    current = options[splits.index(@breakdown)].last
    tag.div(class: "mt-1") do
      safe_join([
        label_tag("breakdown-split", "Split #{splits.first.label.downcase} by", class: "sr-only"),
        picker_select_tag(
          nil,
          options_for_select(options, current),
          id: "breakdown-split",
          class: "h-7 max-w-48 rounded-md border border-slate-300 bg-white px-2 py-0 text-xs font-normal text-slate-900 shadow-sm " \
            "focus:border-slate-500 focus:ring-1 focus:ring-slate-500 focus:outline-none",
          data: {controller: "visit-select", action: "visit-select#change"}
        )
      ])
    end
  end

  # So ticking a figure needs no request. Hidden markup instead would repeat
  # ids and fields, and be found by whatever looks for the ones on show.
  def trend_full(name, **parts)
    tag.script(parts.to_json.html_safe, type: "application/json", data: {trend_full: name})
  end

  # Rates and averages are dashed and counts solid, so a count is told from
  # a rate by more than colour.
  def trend_measures(trend, metrics, fields: trend.selection.fields)
    metrics.select { |metric| fields.include?(metric.field) }.map do |metric|
      ChartsHelper::Measure.new(
        key: metric.field,
        name: metric.label,
        values: trend.values.fetch(metric.field),
        color: metric.color,
        dashed: metric.format != :count,
        inverted: metric.lower_is_better,
        whole: metric.format == :count,
        tick: ->(value) { axis_value(value, metric.format) },
        reading: ->(value) { metric_value(value, metric.format) },
        previous: trend.previous&.fetch(metric.field),
        previous_name: (@period.previous.to_s if trend.previous),
        unshown: trend_unshown(metric, trend.values),
        previous_unshown: trend_unshown(metric, trend.previous)
      )
    end
  end

  # A place in the results can't be had without being shown in them, so with
  # no impressions there is none to miss.
  def trend_unshown(metric, values)
    if metric.format == :position && values&.key?(:impressions)
      values[:impressions].map { |impressions| impressions&.zero? || false }
    end
  end

  # Decided in one place, so a column shows a change or a share, never both;
  # a picked comparison is what the whole table is read against.
  def report_cell_aside(row, metric)
    value = row.value(metric.field)
    if comparing? && @previous_rows
      row_change(value, @previous_rows[@breakdown.keys.map { |key| row[key] }]&.value(metric.field), metric)
    elsif metric.row_change
      nil
    elsif report_shares? && metric.format == :count
      share = share_of_total(value, @totals.value(metric.field))
      tag.span("(#{share})", class: "block basis-full text-xs text-slate-500") if share
    end
  end

  def breakdown_value(row, key)
    value = row.value(key)
    if key == :date
      return link_to(
        url_for(action: :index, **breakdown_query, from: value.iso8601, to: value.iso8601),
        title: "Show #{l(value)} only",
        class: "font-medium text-slate-900 hover:underline"
      ) do
          tag.time(l(value), datetime: value.iso8601)
        end
    end

    shown = if key == :country
      country_label(value)
    else
      DailyReport.value_label(key, value.presence)
    end
    return tag.span("—", class: "text-slate-500") unless shown

    filter = breakdown_filter(key, value)
    return shown unless filter

    link_to shown, url_for(action: :index, **breakdown_query, **filter), title: "Show #{shown} only", class: "text-slate-900 hover:underline"
  end

  # A page is searched by its path, since that's how every report names it.
  def breakdown_filter(key, value)
    return if value.blank?

    field_name, value = if key == :page
      [:page_path, (IndexCoverage.path_of(value) if value)]
    else
      [key, value]
    end
    field = @filtering.fields.find do |candidate|
      candidate.field == field_name && candidate.respond_to?(:exact_query)
    end
    field.exact_query(value) if field && value
  end

  def breakdown_actions(row, key)
    value = row.value(key)
    return if value.blank?

    case key
    when :page
      return unless (live_url = http_url(value))

      safe_join([
        copy_button(value, "Copy URL to clipboard"),
        row_action(live_url, "Open in new tab", "external-link", external: true),
        inspect_action(value),
        request_indexing_action(value)
      ].compact)
    when :page_path
      return unless (live_url = blog_live_url(value))

      safe_join([
        copy_button(live_url, "Copy URL to clipboard"),
        row_action(live_url, "Open in new tab", "external-link", external: true)
      ])
    when :query
      label, url = query_search(value)
      safe_join([
        copy_button(value, "Copy query to clipboard"),
        row_action(url, label, "search", external: true)
      ])
    end
  end

  # Prefers the verdict already held, so opening it spends none of the day's
  # inspection quota. Only sitemap pages, since that's what an inspection is
  # kept against.
  def inspect_action(url)
    known = @inspections&.[](url)
    if known&.[](:inspection)
      row_action(google_search_console_url_inspection_path(known[:inspection]), "Inspect URL", "file-search")
    elsif known
      button_to inspect_url_sitemap_page_path(known[:page]), form_class: "inline-flex", class: ROW_ACTION_CLASS, aria: {label: "Inspect URL"} do
        icon("file-search", size: 15)
      end
    end
  end

  def request_indexing_action(url)
    known = @inspections&.[](url)
    return if known.nil? || known[:indexed]

    button_to request_indexing_sitemap_page_path(known[:page]), method: :patch, form_class: "inline-flex", class: ROW_ACTION_CLASS,
      aria: {label: "Mark as requested"} do
      icon("clock", size: 15)
    end
  end

  # Named by a tooltip drawn from the label, so the name a screen reader
  # hears and the one shown can't drift apart.
  ROW_ACTION_CLASS = "relative inline-flex size-7 items-center justify-center rounded-full text-slate-500 hover:bg-slate-200 hover:text-slate-900 " \
    "focus-visible:outline-2 focus-visible:outline-slate-500 after:pointer-events-none after:absolute after:bottom-full after:left-1/2 after:z-20 " \
    "after:mb-1 after:-translate-x-1/2 after:rounded after:bg-slate-800 after:px-2 after:py-1 after:text-xs after:whitespace-nowrap after:text-white " \
    "after:opacity-0 after:content-[attr(aria-label)] hover:after:opacity-100 focus-visible:after:opacity-100 " \
    "before:pointer-events-none before:absolute before:bottom-full before:left-1/2 before:z-20 before:-translate-x-1/2 before:border-x-4 " \
    "before:border-t-4 before:border-b-0 before:border-x-transparent before:border-t-slate-800 before:opacity-0 before:content-[''] " \
    "hover:before:opacity-100 focus-visible:before:opacity-100"

  # Turbo caches the page as it is, and "Copied" would come back with it.
  def copy_button(text, label)
    icons = safe_join([icon("copy", size: 15, class: "group-data-copied:hidden"), icon("check", size: 15, class: "hidden text-emerald-600 group-data-copied:block")])
    tag.button(
      icons,
      type: "button",
      class: "group #{ROW_ACTION_CLASS}",
      aria: {label: label},
      data: {
        controller: "clipboard",
        clipboard_text_value: text,
        action: "clipboard#copy turbo:before-cache@document->clipboard#reset"
      }
    )
  end

  def row_action(url, label, icon_name, external: false)
    link_to icon(icon_name, size: 15), url, class: ROW_ACTION_CLASS, aria: {label: label}, **(external ? {
      target: "_blank",
      rel: "noopener"
    } : {})
  end
end
