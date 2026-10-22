# encoding: UTF-8

# Inline SVG drawn on the server, so charts need no chart library, no
# third-party script in the CSP, and render in specs like any other markup.
module ChartsHelper
  CHART_HEIGHT = 120
  CHART_WIDTH = 600
  COMPACT_UNITS = {thousand: "K", million: "M", billion: "B"}.freeze
  SHORT_FROM = 1_000
  # Enough dates to place any day without the labels crowding each other in
  # a narrow card.
  MAX_TICKS = 6
  # Fewer than this leaves too few dates to place a point by, so an axis
  # whose ends can't both be labelled at an even step drops the first end.
  MIN_TICKS = 4
  # About half a date label's width, so a label nearer the edge than this is
  # pinned inside rather than centred and cut off.
  EDGE_LABEL_ROOM = 7

  # A single hue so darker plainly reads as more; written out in full so
  # Tailwind's scan finds them.
  HEAT_CLASSES = [
    "bg-slate-100 text-slate-700", "bg-slate-200 text-slate-800", "bg-slate-300 text-slate-900",
    "bg-slate-500 text-white", "bg-slate-700 text-white", "bg-slate-900 text-white"
  ].freeze

  # A single hue so darker plainly reads as more. Zero gets a neutral grey
  # rather than the lightest step, so "none" never reads as "a little".
  MAP_FILLS = %w[fill-[#cde2fb] fill-[#9ec5f4] fill-[#6da7ec] fill-[#3987e5] fill-[#256abf] fill-[#184f95] fill-[#0d366b]].freeze
  MAP_SWATCHES = %w[bg-[#cde2fb] bg-[#9ec5f4] bg-[#6da7ec] bg-[#3987e5] bg-[#256abf] bg-[#184f95] bg-[#0d366b]].freeze
  # Long enough to see the busiest countries come first, short enough that the
  # whole map isn't waited for.
  MAP_BAND_DELAY = 60
  MAP_EMPTY_FILL = "fill-[#f0efec]"

  # In the order validated for touching segments; Other is a neutral at the
  # base so it never sits against the last hue.
  SHARE_COLORS = %w[#2a78d6 #eb6834 #1baf7a #eda100 #e87ba4].freeze
  SHARE_FILLS = %w[fill-[#2a78d6] fill-[#eb6834] fill-[#1baf7a] fill-[#eda100] fill-[#e87ba4]].freeze
  SHARE_SWATCHES = %w[bg-[#2a78d6] bg-[#eb6834] bg-[#1baf7a] bg-[#eda100] bg-[#e87ba4]].freeze
  # Green, blue, amber, orange and pink, by their places in the share colours.
  GRADES = [2, 0, 3, 1, 4].freeze
  SHARE_OTHER_COLOR = "#a8a7a1"
  SHARE_OTHER_FILL = "fill-[#a8a7a1]"
  SHARE_OTHER_SWATCH = "bg-[#a8a7a1]"
  # Past this a slice grows too thin to judge, so the rest fold into Other.
  DONUT_SLICES = 10
  # So each of a donut's slices has a colour of its own; the share colours
  # lead so a donut's first five match the stacked charts.
  WIDE_SHARE_COLORS = (SHARE_COLORS + %w[#7c5cd6 #12a5b8 #a86b32 #6b8e23 #556b8d]).freeze
  WIDE_SHARE_SWATCHES = (SHARE_SWATCHES + %w[bg-[#7c5cd6] bg-[#12a5b8] bg-[#a86b32] bg-[#6b8e23] bg-[#556b8d]]).freeze

  # Shapes as well as colours, so a line is told from its neighbours by more
  # than hue.
  # Kept to a 10×10 box, since the chart tooltip copies these paths.
  MARKERS = {
    circle: "M5 .5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9z",
    square: "M1 1h8v8H1z",
    diamond: "M5 0l5 5-5 5-5-5z",
    triangle_down: "M0 1h10L5 9.5z",
    triangle: "M5 .5L10 9H0z",
    drop: "M5 0C5 0 9 4.6 9 6.5a4 4 0 0 1-8 0C1 4.6 5 0 5 0z"
  }.freeze
  ROW_MARKERS = %i[circle square diamond triangle_down triangle].freeze
  TOTAL_MARKER = :drop
  # Fainter, so the period compared with reads as backdrop to the current one.
  EARLIER_OPACITY = 0.6
  # Fainter still, so a stretch only joined up doesn't read as measured.
  UNSHOWN_OPACITY = 0.35

  # Hex copies of slate-800, slate-400 and slate-600, because the tooltip's
  # keys need raw colours yet must match the drawn marks.
  LINE_COLORS = %w[#1e293b #94a3b8].freeze
  BAR_COLOR = "#475569"
  # A hue no line uses, so a day's event isn't read as one of the series.
  EVENT_COLOR = "#eb6834"
  EVENT_MARKER = :triangle

  # Named for what each date in a run stands for, so a week's point isn't
  # read as a single day's.
  DATE_AXIS_TITLES = {
    hour: "Hour",
    day: "Date",
    week: "Week starting",
    month: "Month",
    year: "Year"
  }.freeze
  DATE_AXIS_FORMATS = {month: "%b %Y", year: "%Y"}.freeze
  # Clock steps a single day's hours are labelled at, so labels fall on round hours.
  HOUR_STEPS = [1, 2, 3, 4, 6, 8, 12].freeze
  UNSETTLED_NOTE = "Data is still being collected"

  # Dash as well as shade, so a second series never relies on colour alone.
  Series = Struct.new(
    :name,
    :values,
    :dashed,
    :color,
    :dotted,
    :marker,
    :against,
    :metric,
    :keys,
    keyword_init: true
  ) do
    def dasharray
      if dotted then "0 4"
      elsif dashed then "4 3"
      end
    end
  end

  # Each on its own scale because clicks and impressions differ a
  # thousandfold, so a shared axis would flatten one into the floor. A
  # position is inverted so up still reads as better, since 1 is the top.
  # A true in unshown marks a place known to have no figure, which a missing
  # sync must not be mistaken for.
  Measure = Struct.new(
    :name,
    :values,
    :color,
    :dashed,
    :inverted,
    :whole,
    :tick,
    :reading,
    :previous,
    :previous_name,
    :key,
    :unshown,
    :previous_unshown,
    keyword_init: true
  )

  ScatterPoint = Struct.new(:x, :y, :color, :tip, keyword_init: true)

  def compact_number(value)
    number_to_human(value, format: "%n%u", units: COMPACT_UNITS, precision: 3, significant: true)
  end

  # Never in a table, since rounded rows can't be told apart. Relative, as
  # the hidden text would otherwise widen a scrolling parent.
  def short_count(number, **options)
    full = number_with_delimiter(number)
    return full if number.abs < SHORT_FROM

    tag.span(title: full, class: ["relative", options[:class]]) do
      safe_join([tag.span(compact_number(number), aria: {hidden: true}), tag.span(full, class: "sr-only")])
    end
  end

  # Stretched to its box so one drawing fits any size. A nil is a stretch with
  # too little to go on, left as a break in the line rather than drawn as zero,
  # and a series reaching below zero is drawn down to its lowest value.
  def sparkline(values, label:)
    width, height = 80, 24
    known = values.compact
    if known.empty? || known.all?(&:zero?)
      return tag.span("—", class: "text-slate-400")
    end

    low = [known.min, 0].min.to_f
    span = [known.max, 0].max.to_f - low
    span = 1.0 if span.zero?
    step = values.size > 1 ? width.to_f / (values.size - 1) : 0
    placed = values.each_with_index.map do |value, index|
      "#{(index * step).round(1)},#{(height - 2 - (value - low) / span * (height - 4)).round(1)}" unless value.nil?
    end
    runs = placed.slice_when { |before, after| before.nil? != after.nil? }.reject do |run|
      run.first.nil?
    end
    end_x, end_y = placed.compact.last.split(",")
    tag.svg(
      viewBox: "0 0 #{width} #{height}",
      preserveAspectRatio: "none",
      role: "img",
      aria: {label: label},
      class: "h-6 w-20 overflow-visible text-slate-500"
    ) do
      safe_join([
        tag.title(label),
        *runs.map do |run|
          next sparkline_dot(*run.first.split(","), 3) if run.size == 1

          tag.polyline(
            points: run.join(" "),
            fill: "none",
            stroke: "currentColor",
            "stroke-width": 1.5,
            "stroke-linejoin": "round",
            "vector-effect": "non-scaling-stroke"
          )
        end,
        # A zero-length round-capped line, since a circle would be squashed
        # by the stretch to the box.
        sparkline_dot(end_x, end_y, 5)
      ])
    end
  end

  def sparkline_dot(x, y, size)
    tag.line(x1: x, y1: y, x2: x, y2: y, stroke: "currentColor", "stroke-width": size, "stroke-linecap": "round", "vector-effect": "non-scaling-stroke")
  end

  # A unit that is a whole word is dropped so it doesn't repeat the label
  # beside the figure.
  def reading_unit(unit)
    unit.to_s.match?(/\A\s*[[:alpha:]]{4,}\s*\z/) ? "" : unit.to_s
  end

  # Both styles start at zero so heights compare honestly.
  def time_chart(points, label:, y_title:, x_title: nil, style: :bars, unit: "", per: :day, events: {}, event_name: nil, unsettled: nil, legend: nil, previous: nil, previous_name: nil, zoom: true)
    unit = reading_unit(unit)
    skip = leading_empty(points.map(&:first), [points.map(&:last), previous].compact)
    points, previous = points.drop(skip), previous&.drop(skip)
    keys = points.map(&:first)
    if style == :line
      return line_chart(
        keys,
        [
          Series.new(name: label, values: points.map(&:last))
        ],
        label: label,
        unit: unit,
        y_title: y_title,
        x_title: x_title,
        per: per,
        events: events,
        event_name: event_name,
        unsettled: unsettled
      )
    end

    events = events.slice(*keys)
    parts = []
    if legend || previous
      parts << swatch_legend([[legend, BAR_COLOR]], dotted: (previous_name if previous))
    end
    parts << event_legend(event_name) if events.any?
    parts << chart_frame(
      keys,
      [*points.map(&:last), *previous].compact.max,
      label,
      x_title: x_title,
      y_title: y_title,
      per: per,
      zoom: zoom,
      overlay: (->(_) { event_markers(keys, events, lines: false) } if events.any?)
    ) do |max|
      marks = [
        bar_marks(points, max, unit, per, events, event_name, unsettled: unsettled, previous: previous, previous_name: previous_name, metric: y_title, zoom: zoom)
      ]
      marks << previous_bars_line(keys, previous, max) if previous
      safe_join(marks)
    end
    safe_join(parts)
  end

  # The rest grouped as :other always takes the grey, so it reads as left
  # over rather than as one more group.
  def share_series(groups)
    groups.each_with_index.map do |(key, values), index|
      other = key == :other
      Series.new(
        name: other ? "Other" : yield(key),
        values: values,
        color: other ? SHARE_OTHER_COLOR : SHARE_COLORS[index]
      )
    end
  end

  # The earlier period's lines are dotted in each row's own colour, after
  # the lines they belong to so the rows keep their positions for the
  # ranking's highlighting.
  def breakdown_series(chart)
    with_total = chart.plotting.total
    rows = chart.rows.zip(SHARE_COLORS, ROW_MARKERS)
    series = []
    if with_total
      series << Series.new(
        name: "Total",
        values: chart.total,
        dotted: true,
        marker: TOTAL_MARKER
      )
    end
    series.concat(rows.map do |row, color, marker|
      Series.new(
        name: row.label,
        values: row.daily,
        color: color,
        marker: marker
      )
    end)
    return series unless chart.previous_name

    offset = with_total ? 1 : 0
    earlier = []
    if with_total
      earlier << Series.new(
        name: "Total, #{chart.previous_name}",
        values: chart.previous_total,
        dotted: true,
        marker: TOTAL_MARKER,
        against: series.first
      )
    end
    earlier.concat(rows.each_with_index.map do |(row, color, marker), index|
      Series.new(
        name: "#{row.label}, #{chart.previous_name}",
        values: row.previous_daily,
        color: color,
        marker: marker,
        dotted: true,
        against: series[index + offset]
      )
    end)
    series + earlier
  end

  def breakdown_ranking_rows(chart)
    chart.rows.zip(SHARE_SWATCHES, SHARE_COLORS, ROW_MARKERS).map do |row, swatch, color, marker|
      [row.label, row.value, swatch, color, marker]
    end
  end

  # For bars that each name a kind of their own, in the colours a donut
  # would give them.
  def kind_rows(counts)
    counts.to_a.zip(WIDE_SHARE_SWATCHES.cycle, WIDE_SHARE_COLORS.cycle).map(&:flatten)
  end

  # For bands that run from best to worst, so the colour says which end a
  # bar is at.
  def graded_rows(counts)
    counts.to_a.zip(GRADES).map do |row, grade|
      [*row, SHARE_SWATCHES[grade], SHARE_COLORS[grade]]
    end
  end

  # Left out where the period leaves only days to show, since there is
  # nothing to choose between.
  def chart_granularity_picker(granularity, label, id = nil, param: :by, period: @period, least: "day")
    options = ChartGranularity.options(period, least: least)
    return if options.empty?

    render "shared/chart_granularity", granularity: granularity, options: options, label: label, id: id || "chart-by", param: param
  end

  # The first part sits at the base so its height can be read straight off
  # the axis. A line gets its own scale because its figures differ in size
  # from the bars'. A part below zero can't be stacked, so it is left undrawn
  # and only read out; total_name adds each bar's sum to the readout, so a stack's height can be read as a figure.
  def stacked_chart(keys, series, label:, y_title:, x_title: nil, per: :day, titles: nil, unsettled: nil, previous: nil, previous_name: nil, line: nil, total_name: nil)
    skip = leading_empty(keys, [*[*series, line].compact.map(&:values), previous].compact)
    keys, series, titles, previous = keys.drop(skip), trimmed_series(series, skip), titles&.drop(skip), previous&.drop(skip)
    if line && skip.positive?
      line = line.dup.tap { |copy| copy.values = line.values.drop(skip) }
    end
    totals = keys.each_index.map do |index|
      series.sum { |part| [part.values[index].to_i, 0].max }
    end
    top = round_top([*totals, *previous&.compact].max.to_f, whole: true)
    line_top = round_top(line.values.compact.max.to_f, whole: line.whole) if line
    entries = series.map { |part| [part.name, part.color] }
    entries << [line.name, line.color, true] if line
    parts = [
      swatch_legend(
        entries,
        dotted: (previous_name if previous),
        joined: line && gap_joins(line.values).any?
      ),
      chart_frame(
        keys,
        top,
        label,
        x_title: x_title,
        y_title: y_title,
        per: per,
        left: series.any?,
        right: (measure_axis(line, line_top, side: :right, outer: false, tall: false) if line)
      ) do |max|
        marks = [
          stacked_marks(
            keys,
            series,
            max,
            per,
            titles,
            unsettled: unsettled,
            previous: previous,
            previous_name: previous_name,
            line: line,
            line_top: line_top,
            total_name: total_name
          )
        ]
        marks << previous_bars_line(keys, previous, max) if previous
        marks << measure_line(keys, line, line_top, series: series.size) if line
        safe_join(marks)
      end
    ]
    tag.div(
      safe_join(parts),
      class: "min-w-0",
      data: {controller: "series-highlight"}
    )
  end

  # Drawn over the bars it shares a chart with, in runs so a day without
  # data is a gap rather than a drop to zero, yet joined faintly so the
  # trend still reads across it. A day with data on neither side gets a dot,
  # or it would show nothing though the readout has a figure for it; not a
  # circle, which the stretch to the box would squash.
  def measure_line(keys, measure, top, series:)
    max = [top.to_f, 1].max
    at = ->(value) { ((1 - value.to_f / max) * CHART_HEIGHT).round(2) }
    joins = gap_joins(measure.values).map do |points|
      tag.polyline(
        id: chart_mark_id(measure.name, "join", keys, points),
        points: points.map do |value, index|
          "#{point_x(index, keys.size)},#{at.(value)}"
        end.join(" "),
        fill: "none",
        stroke: measure.color,
        "stroke-width": 2,
        "stroke-dasharray": "4 3",
        "stroke-opacity": UNSHOWN_OPACITY,
        "vector-effect": "non-scaling-stroke",
        class: "chart-rise pointer-events-none transition-opacity",
        data: {series: series}
      )
    end
    safe_join(joins + line_runs(measure.values).map do |run|
      id = chart_mark_id(measure.name, keys, run)
      points = run.map do |value, index|
        [point_x(index, keys.size), at.(value)]
      end
      if points.one?
        x, y = points.first
        next tag.line(
          id: id,
          x1: x,
          y1: y,
          x2: x,
          y2: y,
          stroke: measure.color,
          "stroke-width": 6,
          "stroke-linecap": "round",
          "vector-effect": "non-scaling-stroke",
          class: "chart-rise pointer-events-none transition-opacity",
          data: {series: series}
        )
      end

      tag.polyline(
        id: id,
        points: points.map { |point| point.join(",") }.join(" "),
        fill: "none",
        stroke: measure.color,
        "stroke-width": 2,
        "stroke-linejoin": "round",
        "vector-effect": "non-scaling-stroke",
        class: "chart-rise pointer-events-none transition-[opacity,stroke-width]",
        data: {series: series, series_line: ""}
      )
    end)
  end

  # One shared axis so series are only ever compared in the same unit.
  # A linked chart leaves the picking to what wraps it, or a pick here
  # wouldn't reach the chart beside it.
  def line_chart(keys, series, label:, y_title:, x_title: nil, unit: "", linked: false, per: :day, events: {}, event_name: nil, unsettled: nil, precision: nil)
    unit = reading_unit(unit)
    skip = leading_empty(keys, series.map(&:values))
    keys, series = keys.drop(skip), trimmed_series(series, skip)
    max = series.flat_map(&:values).compact.max
    events = events.slice(*keys)
    # Keyed only where a join is drawn, so the key never names a mark that
    # isn't there.
    joined = series.any? { |line| gap_joins(line.values).any? }
    legend = chart_legend(
      series,
      selectable: linked || series.size > 1,
      events: (event_name if events.any?),
      joined: joined
    )
    parts = []
    parts << legend if series.size > 1 || events.any? || joined
    parts << chart_frame(
      keys,
      max,
      label,
      x_title: x_title,
      y_title: y_title,
      crosshair: true,
      lines: true,
      per: per,
      overlay: ->(top) {
        safe_join([line_end_markers(keys, series, top, per), event_markers(keys, events)])
      }
    ) do |top|
      line_marks(keys, series, top, unit, per, events, event_name, unsettled: unsettled, y_title: y_title, precision: precision)
    end
    return safe_join(parts) if linked || series.size < 2

    tag.div(
      safe_join(parts),
      class: "min-w-0",
      data: {
        controller: "series-highlight",
        action: "chart-tooltip:show->series-highlight#near chart-tooltip:hide->series-highlight#restore"
      }
    )
  end

  # An axis per figure in its line's colour, so a line is read against the
  # scale it was drawn on. Past two, the outer axes give way on
  # a phone, which has no room for four; the readout still has every figure.
  # With settle_keys, a day still being collected is set apart, so a figure
  # that can still change isn't read as final.
  # Without spanning, the dates would shift as figures are ticked, since each
  # has its own first and last day.
  def measures_chart(keys, measures, label:, per: :day, unsettled: nil, settle_keys: false, previous_keys: nil, spanning: [])
    skip = leading_empty(keys, measures.flat_map do |measure|
      [measure.values, measure.previous].compact
    end + spanning)
    if skip.positive?
      keys = keys.drop(skip)
      previous_keys = previous_keys&.drop(skip)
      measures = measures.map do |measure|
        measure.dup.tap do |copy|
          %i[values previous unshown previous_unshown].each do |part|
            copy[part] = measure[part]&.drop(skip)
          end
        end
      end
    end
    x = ->(index) { point_x(index, keys.size) }
    tops = measures.map { |measure| measure_top(measure) }
    ys = measures.zip(tops).map do |measure, top|
      ->(value) {
        ((measure.inverted ? value.to_f / top : 1 - value.to_f / top) * CHART_HEIGHT).round(2)
      }
    end
    first_settling = keys.index { |key| unsettled_note(key, per, unsettled) } if settle_keys
    lines = measures.each_with_index.flat_map do |measure, index|
      line_runs(measure.values).flat_map do |run|
        settled, settling = if first_settling
          run.partition { |_, i| i < first_settling }
        else
          [run, []]
        end
        # A stretch is only as unsure as the day it starts from, so the one
        # into the first day still collected stays solid.
        settled.push(settling.first) if settled.any? && settling.any?
        [[settled, ("4 3" if measure.dashed && !settle_keys)], [settling, "0 4"]].filter_map do |points, dashes|
          # One point is no stretch: a last day alone still collected is
          # told apart by its readout.
          next if points.size < 2 && dashes == "0 4"
          next if points.empty?

          tag.polyline(
            id: chart_mark_id(measure.name, per, keys, points),
            points: points.map { |value, i| "#{x.(i)},#{ys[index].(value)}" }.join(" "),
            fill: "none",
            stroke: measure.color,
            "stroke-width": 2,
            "stroke-linejoin": "round",
            "stroke-dasharray": dashes,
            "stroke-linecap": ("round" if dashes == "0 4"),
            "vector-effect": "non-scaling-stroke",
            class: [measure_growth(measure), "pointer-events-none"],
            data: {figure: measure.key || measure.name}
          )
        end
      end
    end
    previous_lines = measures.each_with_index.flat_map do |measure, index|
      line_runs(measure.previous || []).map do |run|
        tag.polyline(
          id: chart_mark_id(measure.name, "previous", per, keys, run),
          points: run.map { |value, i| "#{x.(i)},#{ys[index].(value)}" }.join(" "),
          fill: "none",
          stroke: measure.color,
          "stroke-width": 2,
          "stroke-linejoin": "round",
          "stroke-linecap": "round",
          "stroke-dasharray": "0 4",
          "stroke-opacity": 0.6,
          "vector-effect": "non-scaling-stroke",
          class: [measure_growth(measure), "pointer-events-none"],
          data: {previous: "", figure: measure.key || measure.name}
        )
      end
    end
    joins = measures.each_with_index.flat_map do |measure, index|
      [[measure.values, false], [measure.previous, true]].flat_map do |values, previous|
        gap_joins(values || []).map do |points|
          dotted = previous ||
                     (first_settling && points.first.last >= first_settling)
          tag.polyline(
            id: chart_mark_id(measure.name, "join", *("previous" if previous), per, keys, points),
            points: points.map { |value, i| "#{x.(i)},#{ys[index].(value)}" }.join(" "),
            fill: "none",
            stroke: measure.color,
            "stroke-width": 2,
            "stroke-dasharray": (dotted ? "0 4" : ("4 3" if measure.dashed && !settle_keys)),
            "stroke-linecap": ("round" if dotted),
            "stroke-opacity": UNSHOWN_OPACITY,
            "vector-effect": "non-scaling-stroke",
            class: [measure_growth(measure), "pointer-events-none"],
            data: {
              join: "",
              figure: measure.key || measure.name,
              **(previous ? {previous: ""} : {})
            }
          )
        end
      end
    end
    earlier = previous_keys || previous_chart_keys(keys, per)
    named = ->(name, key, compared, period_name = nil) {
      compared_name(name, key, per, compared, period_name)
    }
    # A figure with nothing to compare still says its day, since the readout
    # is headed by a place in the period rather than a date.
    chart_compared = measures.any? { |measure| measure.previous.present? }
    hits = keys.each_with_index.map do |key, index|
      settling = unsettled_note(key, per, unsettled).present?
      rows = measures.each_with_index.flat_map do |measure, measure_index|
        value = measure.values[index]
        compared = measure.previous.present?
        current = {
          value: value.nil? ? missing_reading(measure.unshown, index) : measure.reading.(value),
          **named.(measure.name, key, chart_compared),
          color: measure.color,
          figure: measure.key,
          dashed: (true if measure.dashed && !settle_keys),
          dotted: (true if settle_keys && settling),
          y: (ys[measure_index].(value) unless value.nil?)
        }.compact
        next [current] unless compared

        before = measure.previous[index]
        unless value.nil? || before.nil?
          current.merge!(change: compare_change(value, before), tone: (value <=> before if value && before))
        end
        [current, {
          value: before.nil? ? missing_reading(measure.previous_unshown, index) : measure.reading.(before),
          **named.(measure.name, earlier&.at(index), true, measure.previous_name),
          color: measure.color,
          figure: measure.key,
          dotted: true,
          earlier: true,
          y: (ys[measure_index].(before) unless before.nil?)
        }.compact]
      end
      tag.rect(
        y: 0,
        height: CHART_HEIGHT,
        fill: "transparent",
        data: chart_tip(time_tip_title(key, per, index, chart_compared), rows, x: x.(index), note: (UNSETTLED_NOTE if settling), key: zoom_key(key, per)),
        **point_hit(index, keys.size)
      )
    end
    # Raised, or the right-hand axis, drawn later, would run across the last dots.
    markers = measures.each_with_index.flat_map do |measure, index|
      known = measure.values.each_index.reject { |i| measure.values[i].nil? }
      [known.first, known.last].compact.uniq.map do |i|
        tag.span(
          id: chart_mark_id(measure.name, "end", per, keys, i, measure.values[i]),
          class: "chart-end pointer-events-none absolute z-1 size-2 -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-white",
          style: "#{"--chart-base: 0%; " if measure.inverted}left: #{(x.(i) / CHART_WIDTH * 100).round(2)}%; top: #{(ys[index].(measure.values[i]) / CHART_HEIGHT * 100).round(2)}%; " \
            "background-color: #{measure.color}",
          data: {
            line_end: "",
            figure: measure.key || measure.name
          },
          aria: {hidden: true}
        )
      end
    end
    axes = measures.zip(tops).each_with_index.map do |(measure, top), index|
      measure_axis(measure, top, side: index.even? ? :left : :right, outer: index > 1)
    end

    # Under the chart, where shared/trend puts its dotted key, so both keys
    # are found in one place.
    key = if joins.any?
      tag.p(class: "mt-2 flex justify-end text-xs text-slate-500") do
        join_key(:span)
      end
    end
    tag.figure(class: "min-w-0") do
      chart = chart_tooltip(label: label, crosshair: true, class: "grid grid-cols-[auto_minmax(0,1fr)_auto]") do
        safe_join([
          tag.div(class: "flex", data: {axes: "2,0"}) do
            safe_join(axes.values_at(2, 0).compact)
          end,
          tag.div(class: ["relative min-w-0", zoom_cursor(keys, per)], data: {controller: "chart-motion"}) do
            safe_join([
              tag.svg(
                viewBox: "0 0 #{CHART_WIDTH} #{CHART_HEIGHT}",
                preserveAspectRatio: "none",
                role: "img",
                aria: {label: label},
                class: "block h-56 w-full overflow-visible"
              ) do
                  safe_join([grid_lines, *joins, *previous_lines, *lines.reverse, *hits])
                end,
              *markers
            ])
          end,
          tag.div(class: "flex", data: {axes: "1,3"}) do
            safe_join(axes.values_at(1, 3).compact)
          end,
          tag.span, x_axis(keys, format: DATE_AXIS_FORMATS[per], inset: nil, lines: true, per: per), tag.span,
          tag.span, axis_title(DATE_AXIS_TITLES.fetch(per), class: "mt-1 text-center"), tag.span
        ])
      end
      safe_join([chart, key].compact)
    end
  end

  # A figure's side and place depend on which others are ticked, which the
  # browser can't work out an axis for without a request.
  def measure_axes(measures)
    measures.to_h do |measure|
      [
        measure.key,
        Array.new(4) do |index|
          measure_axis(measure, measure_top(measure), side: index.even? ? :left : :right, outer: index > 1)
        end
      ]
    end
  end

  # Or its marks would count as repeats of the first chart's, and every line
  # would grow again when one is ticked.
  def redrawn_chart
    names, @chart_mark_ids = @chart_mark_ids, nil
    yield
  ensure
    @chart_mark_ids = names
  end

  # Bars across rather than up, so long names stay readable. The readout
  # repeats the name in full because a touch screen never shows a title.
  # Round gridlines so a bar's length can be read off the axis as well as
  # from its figure.
  def ranking_chart(rows, label:, total:, x_title:, y_title:, first_series: nil, previous: nil, previous_name: nil, changes: {}, links: {})
    step, top = axis_scale(rows.map { |_, value, _| value.to_f }.max.to_f)
    ticks = (0..(top / step).round).map { |index| index * step }
    columns = "grid grid-cols-[minmax(0,11rem)_1fr] gap-x-3"
    tag.figure(class: "flex min-w-0 flex-1 flex-col") do
      safe_join([
        tag.div(class: [columns, "mb-1 px-1"], aria: {hidden: true}) do
          safe_join([axis_title(y_title, class: "truncate text-left"), tag.span])
        end,
        chart_tooltip(label: label, class: "flex flex-1 flex-col") do
          tag.ul(class: "grid flex-1 auto-rows-fr text-xs") do
            safe_join(rows.each_with_index.map do |(name, value, swatch, color, marker), index|
              share = share_of_total(value, total)
              readings = if previous
                compared_readings(
                  x_title,
                  number_with_delimiter(value),
                  number_with_delimiter(previous[name].to_i),
                  previous_name,
                  color: color,
                  current_value: value,
                  before_value: previous[name].to_i
                )
              else
                [{
                  value: number_with_delimiter(value),
                  name: x_title,
                  color: color,
                  marker: marker
                }.compact]
              end
              readings << {value: share, name: "Share of total"} if share
              tip = chart_tip(name, readings)
              tip = tip.merge(series: first_series + index) if first_series
              tag.li(
                class: [columns, "min-h-8 rounded px-1 transition-[opacity,background-color] has-data-active:bg-slate-100", ("cursor-pointer" if first_series)],
                data: ({
                  action: "click->series-highlight#toggle",
                  series_highlight_series_param: first_series + index
                } if first_series)
              ) do
                safe_join(
                  [
                    tag.span(class: "flex min-w-0 flex-wrap items-center gap-x-1 self-center", data: ({series: first_series + index} if first_series)) do
                      safe_join([chart_row_name(name, links[name]), changes[name]].compact, " ")
                    end,
                    tag.div(class: "relative flex items-center py-1", data: tip) do
                      safe_join([
                        *ticks.drop(1).map do |tick|
                          tag.span(class: "absolute inset-y-0 w-px bg-slate-200", style: "left: #{(tick / top * 100).round(2)}%", aria: {hidden: true})
                        end,
                        tag.span(class: "absolute inset-y-0 left-0 w-px bg-slate-300", aria: {hidden: true}),
                        tag.span(class: "absolute top-1/2 -left-1.5 h-px w-1.5 bg-slate-300", aria: {hidden: true}),
                        tag.div(class: ["chart-spread relative h-5 shrink-0 rounded-r-sm", swatch], style: "width: #{(value.to_f / top * 100).round(2)}%")
                      ])
                    end
                  ],
                  " "
                )
              end
            end)
          end
        end,
        tag.div(class: [columns, "px-1"], aria: {hidden: true}) do
          safe_join([
            tag.span,
            value_axis(ticks) { |tick| (tick / top * 100).round(2) }
          ])
        end,
        tag.div(class: [columns, "px-1"], aria: {hidden: true}) do
          safe_join([tag.span, axis_title(x_title, class: "mt-1 text-center")])
        end
      ])
    end
  end

  # Joined so the gap between the two figures is what's read rather than
  # either alone; shaped as well as coloured so they're told apart without
  # hue. A fixed scale, since a score out of 100 means the same whatever the
  # highest one is.
  def dumbbell_chart(rows, keys:, label:, x_title:, y_title:, top: 100, ticks: [0, 25, 50, 75, 100], links: {})
    columns = "grid grid-cols-[minmax(0,1fr)_minmax(0,2fr)] gap-x-3 sm:grid-cols-[minmax(0,11rem)_1fr]"
    left = ->(value) { (value.to_f / top * 100).clamp(0, 100).round(2) }
    tag.figure(class: "min-w-0", data: {controller: "series-highlight"}) do
      safe_join([
        tag.ul(class: "mb-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600") do
          safe_join(keys.each_with_index.map do |(name, color, marker), index|
            legend_item(
              [marker_svg(marker, color, size: 10), name],
              name,
              index,
              selectable: keys.size > 1
            )
          end)
        end,
        tag.div(class: [columns, "mb-1 px-1"], aria: {hidden: true}) do
          safe_join([axis_title(y_title, class: "truncate text-left"), tag.span])
        end,
        chart_tooltip(label: label) do
          tag.ul(class: "grid text-xs") do
            safe_join(rows.map do |name, values|
              known = values.compact
              readings = keys.zip(values).map do |(key, color, marker), value|
                {
                  value: value.nil? ? "No data" : number_with_delimiter(value.round),
                  name: key,
                  color: color,
                  marker: marker
                }
              end
              readings << {
                value: number_with_delimiter((known.max - known.min).round),
                name: "Gap",
                color: "#94a3b8"
              } if known.size > 1
              # On the track alone, so the name and the axis don't open the readout.
              tag.li(class: [columns, "min-h-8 rounded px-1 transition-colors has-data-active:bg-slate-100"]) do
                safe_join(
                  [
                    chart_row_name(name, links[name], class: "self-center"),
                    tag.div(class: "relative h-8", data: chart_tip(name, readings)) do
                      parts = [
                        *ticks.map do |tick|
                          tag.span(class: "absolute inset-y-0 w-px bg-slate-200", style: "left: #{left.(tick)}%", aria: {hidden: true})
                        end
                      ]
                      if known.size > 1
                        parts << tag.span(
                          class: "absolute top-1/2 h-0.5 -translate-y-1/2 bg-slate-400",
                          style: "left: #{left.(known.min)}%; width: #{(left.(known.max) - left.(known.min)).round(2)}%",
                          aria: {hidden: true}
                        )
                      end
                      parts.concat(keys.zip(values).each_with_index.filter_map do |((_, color, marker), value), index|
                        next if value.nil?

                        tag.span(
                          marker_svg(marker, color, size: 10, outline: true),
                          style: "left: #{left.(value)}%",
                          aria: {hidden: true},
                          class: "pointer-events-none absolute top-1/2 flex -translate-x-1/2 -translate-y-1/2 transition-opacity",
                          data: {series: index}
                        )
                      end)
                      safe_join(parts)
                    end
                  ],
                  " "
                )
              end
            end)
          end
        end,
        tag.div(class: [columns, "px-1"], aria: {hidden: true}) do
          safe_join([tag.span, value_axis(ticks, &left)])
        end,
        tag.div(class: [columns, "px-1"], aria: {hidden: true}) do
          safe_join([tag.span, axis_title(x_title, class: "mt-1 text-center")])
        end
      ])
    end
  end

  # Against a dashed curve of what's usual so a row far off it stands out.
  # The points sit over the SVG rather than in it, so they stay round however
  # wide the chart is drawn. y_min keeps a measure that falls below zero on
  # the chart, and lines mark levels such as a median the points are read against.
  def scatter_chart(points, label:, x_title:, y_title:, x_max:, x_ticks:, y_tick:, curve: [], key: [], x_min: 1, x_tick: ->(tick) {
    tick
  },
    y_min: 0, y_max: nil, lines: [])
    y_top = y_max ||
              round_top([*points.map(&:y), *curve.map(&:last)].compact.max.to_f)
    y_span = y_top - y_min
    left = ->(x) {
      ((x.to_f - x_min) / (x_max - x_min) * 100).clamp(0, 100).round(2)
    }
    top = ->(y) {
      (100 - (y.to_f - y_min) / y_span * 100).clamp(0, 100).round(2)
    }
    line = if curve.size > 1
      tag.polyline(
        points: curve.map do |x, y|
          "#{(left.(x) * CHART_WIDTH / 100).round(2)},#{(top.(y) * CHART_HEIGHT / 100).round(2)}"
        end.join(" "),
        fill: "none",
        stroke: LINE_COLORS.first,
        "stroke-width": 2,
        "stroke-dasharray": "4 3",
        "vector-effect": "non-scaling-stroke",
        class: "pointer-events-none"
      )
    end
    levels = lines.map do |level|
      y = (top.(level[:y]) * CHART_HEIGHT / 100).round(2)
      tag.line(
        x1: 0,
        x2: CHART_WIDTH,
        y1: y,
        y2: y,
        stroke: level[:color] || LINE_COLORS.first,
        "stroke-width": level[:width] || 2,
        "stroke-dasharray": ("4 3" if level[:dashed]),
        "vector-effect": "non-scaling-stroke",
        class: "pointer-events-none"
      )
    end
    dots = points.map do |point|
      # Matched to its key by colour, so a point needs no series of its own.
      series = key.index { |_, color| color == point.color }
      tag.span(
        class: "absolute size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full ring-1 ring-white transition-opacity hover:ring-2 hover:ring-slate-900 " \
          "data-active:z-10 data-active:ring-2 data-active:ring-slate-900",
        style: "left: #{left.(point.x)}%; top: #{top.(point.y)}%; background-color: #{point.color}",
        data: point.tip.merge({series: series}.compact)
      )
    end
    tag.figure(class: "min-w-0", data: ({controller: "series-highlight"} if key.any?)) do
      parts = []
      parts << swatch_legend(key) if key.any?
      parts << chart_tooltip(label: label) do
        tag.div(class: "flex") do
          safe_join([
            y_axis_block(y_title, [y_tick.(y_top), y_tick.(y_min + y_span / 2.0), y_tick.(y_min)], tall: true),
            tag.div(class: "relative min-w-0 flex-1") do
              safe_join([
                tag.svg(
                  viewBox: "0 0 #{CHART_WIDTH} #{CHART_HEIGHT}",
                  preserveAspectRatio: "none",
                  role: "img",
                  aria: {label: label},
                  class: "block h-56 w-full overflow-visible"
                ) do
                    safe_join([grid_lines, *levels, line].compact)
                  end,
                *dots
              ])
            end
          ])
        end
      end
      parts << tag.div(class: "relative ml-14 h-5.5 border-t border-slate-300 text-xs text-slate-400", aria: {hidden: true}) do
        safe_join(x_ticks.flat_map do |tick|
          [tag.span(x_tick.(tick), style: "left: #{left.(tick)}%", class: ["absolute top-1.5 whitespace-nowrap tabular-nums", ("-translate-x-1/2" unless tick == x_min)]),
           tag.span(class: "absolute top-0 h-1 w-px bg-slate-300", style: "left: #{left.(tick)}%")]
        end)
      end
      parts << axis_title(x_title, class: "mt-1 ml-14 text-center")
      safe_join(parts)
    end
  end

  # Log-scaled because a few cells hold most of the views, and a linear
  # scale would leave the rest the same pale shade.
  def heat_class(value, max)
    return "bg-white text-slate-300" if value.to_f.zero?

    HEAT_CLASSES[[(Math.log(value + 1) / Math.log(max + 1) * (HEAT_CLASSES.size - 1)).round, HEAT_CLASSES.size - 1].min]
  end

  # Apart from chart_frame so a heatmap or a strip of days gets the same
  # readout as a chart. touch-pan-y so vertical swipes still scroll the page
  # while sideways ones read across the days.
  def chart_tooltip(label:, crosshair: false, **options, &block)
    tag.div(
      class: ["group/chart relative touch-pan-y touch-pinch-zoom rounded focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-slate-400",
        options[:class]],
      tabindex: 0,
      role: "group",
      aria: {label: "#{label}. Arrow keys read each value."},
      data: {
        controller: "chart-tooltip",
        action: "pointerdown->chart-tooltip#point pointermove->chart-tooltip#point pointerleave->chart-tooltip#leave pointercancel->chart-tooltip#cancel " \
          "focus->chart-tooltip#focus blur->chart-tooltip#hide keydown->chart-tooltip#key"
      }
    ) do
      parts = [capture(&block)]
      if crosshair
        parts << tag.span(hidden: true, class: "pointer-events-none absolute w-px bg-slate-400", data: {chart_tooltip_target: "crosshair"})
      end
      parts << tag.div(
        hidden: true,
        role: "status",
        class: "pointer-events-none fixed z-50 max-w-xs rounded-md border border-slate-200 bg-white px-3 py-2 text-xs shadow-lg",
        data: {chart_tooltip_target: "tooltip"}
      )
      safe_join(parts)
    end
  end

  # JSON so names reach the page as text, never as markup.
  def chart_tip(title, rows, x: nil, note: nil, key: nil, href: nil)
    # So the figures read together rather than each split from the next by what
    # it was in the period compared with.
    rows = rows.partition { |row| !row[:earlier] }.flatten(1)
    {
      chart_tooltip_target: "hit",
      tip: {title: title, rows: rows, x: x, note: note, key: key, href: href}.compact.to_json
    }
  end

  # Only a day can become a period to zoom to, since a week or month would
  # need a bucket's end the chart doesn't carry.
  def zoom_key(key, per)
    if @period && per.to_s == "day" && key.respond_to?(:strftime)
      key.to_date.iso8601
    end
  end

  # The crosshair promises a drag to zoom, so a chart that can't be zoomed
  # keeps the plain pointer.
  def zoom_cursor(keys, per)
    "cursor-crosshair" if keys.first && zoom_key(keys.first, per)
  end

  # A log scale, since a few countries hold most of the traffic and a linear
  # one would leave every other country the same pale shade. With nothing
  # counted, in this period or the one compared with, only the countries are
  # drawn, with no readouts, shading or key, so the map and globe still show
  # the world rather than a blank card or a tooltip of noughts.
  def world_map(counts, label:, unit:, previous: nil, previous_name: nil, links: {}, details: {}, also: [])
    max = counts.values.max.to_i
    counted = max.positive? || previous.to_h.values.any?(&:positive?)
    off_map = counts.reject do |code, count|
      WorldMap.codes.include?(code) ||
        code == CountryCodes::UNKNOWN ||
        count.zero?
    end
    tag.figure(class: "min-w-0", data: {
      controller: "map-view",
      action: "map-zoom:move->map-view#zoomed globe:spin->map-view#spun"
    }) do
      parts = [
        map_view_toolbar,
        # Hidden until the browser picks it, since the globe is shown first.
        tag.div(hidden: true, data: {map_view_target: "flat"}) do
          chart_tooltip(label: label) do
            tag.div(class: "touch-pan-y", data: {
              controller: "map-zoom",
              action: "pointerdown->map-zoom#grab pointermove->map-zoom#drag pointerup->map-zoom#release pointercancel->map-zoom#release wheel->map-zoom#wheel:!passive dblclick->map-zoom#double"
            }) do
              tag.svg(
                viewBox: "0 0 #{WorldMap.width} #{WorldMap.height}",
                width: WorldMap.width,
                height: WorldMap.height,
                role: "img",
                aria: {label: label},
                class: "h-auto w-full",
                data: {map_zoom_target: "svg"}
              ) do
                safe_join(WorldMap.countries.map do |country|
                  next tag.path(d: country.path, class: [MAP_EMPTY_FILL, "stroke-white"], "stroke-width": 0.5, data: {code: country.code}) unless counted

                  count = counts.fetch(country.code, 0)
                  rows = [
                    {
                      value: number_with_delimiter(count),
                      name: unit.pluralize(count).upcase_first
                    }
                  ]
                  outline = "stroke-white"
                  width = 0.5
                  if previous
                    before = previous.fetch(country.code, 0)
                    rows = compared_readings(
                      unit.pluralize.upcase_first,
                      number_with_delimiter(count),
                      number_with_delimiter(before),
                      previous_name,
                      current_value: count,
                      before_value: before
                    )
                    outline, width = map_outline(count, before)
                  end
                  rows += also.flat_map do |name, others, earlier|
                    map_reading(name, others.fetch(country.code, 0), earlier&.fetch(country.code, 0), previous_name)
                  end
                  rows += details[country.code].to_a.map do |name, value|
                    {value: number_with_delimiter(value), name: name}
                  end
                  tag.path(
                    d: country.path,
                    class: [map_fill(count, max), outline, "chart-appear hover:opacity-75 data-active:opacity-75"],
                    "stroke-width": width,
                    style: "--chart-delay: #{map_delay(count, max)}ms",
                    data: chart_tip("#{country_flag(country.code)} #{country.name}", rows, href: links[country.code]).merge(code: country.code, count: count)
                  )
                end)
              end
            end
          end
        end,
        globe_view(
          label,
          unit: unit,
          focus: counts.select { |_, count| count.positive? }.max_by(&:last)&.first,
          counted: counted
        )
      ]
      parts << map_legend(max, unit, compared: previous.present?) if counted
      if off_map.any?
        parts << tag.figcaption(class: "mt-1 text-xs text-slate-500") do
          "Too small for the map: " + off_map.sort_by { |code, count|
            [-count, code]
          }
            .map { |code, count|
              "#{country_label(code)} #{number_with_delimiter(count)}"
            }.join(", ")
        end
      end
      safe_join(parts)
    end
  end

  # Zoom buttons as well as gestures, since a wheel or pinch can't be found
  # by someone who doesn't know it is there. They sit beside the switch
  # rather than over the map, so they don't cover countries. A turning globe
  # needs a way to stop it that hovering can't give a finger or a keyboard.
  def map_view_toolbar
    view_button = "rounded px-2.5 py-1 text-xs font-medium text-slate-600 hover:text-slate-900 aria-pressed:bg-white aria-pressed:text-slate-900 aria-pressed:shadow-sm " \
      "focus-visible:outline-2 focus-visible:outline-slate-400"
    zoom_button = "grid size-7 place-items-center rounded border border-slate-200 bg-white/90 text-slate-700 shadow-sm " \
      "hover:bg-slate-50 focus-visible:outline-2 focus-visible:outline-slate-400 disabled:cursor-default disabled:text-slate-300 disabled:hover:bg-white/90"
    tag.div(class: "mb-2 flex items-center gap-2") do
      safe_join([
        tag.div(class: "inline-flex gap-0.5 rounded-md bg-slate-100 p-0.5", role: "group", aria: {label: "Show as"}) do
          safe_join([["Map", "flat", false], ["Globe", "globe", true]].map do |text, view, pressed|
            tag.button(
              text,
              type: "button",
              class: view_button,
              aria: {pressed: pressed},
              data: {
                action: "map-view#show",
                map_view_target: "toggle",
                view: view
              }
            )
          end)
        end,
        tag.div(class: "flex gap-1") do
          safe_join([
            tag.button(
              icon("plus"),
              type: "button",
              class: zoom_button,
              aria: {label: "Zoom in"},
              data: {
                action: "map-view#in",
                map_view_target: "in"
              }
            ),
            tag.button(
              icon("minus"),
              type: "button",
              class: zoom_button,
              aria: {label: "Zoom out"},
              data: {
                action: "map-view#out",
                map_view_target: "out"
              },
              disabled: true
            )
          ])
        end,
        tag.div(class: "ml-auto flex gap-1", data: {map_view_target: "globeControls"}) do
          safe_join([
            tag.button(
              type: "button",
              class: zoom_button,
              aria: {label: "Stop turning"},
              data: {
                action: "map-view#spin",
                map_view_target: "spin"
              }
            ) do
              safe_join([icon("pause", data: {spin_icon: "on"}), icon("play", class: "hidden", data: {spin_icon: "off"})])
            end,
            tag.button(icon("locate-fixed"), type: "button", class: zoom_button, aria: {label: "Back to the top country"}, data: {action: "map-view#reset"})
          ])
        end
      ])
    end
  end

  # Empty, since its countries are the flat map's, copied over and turned
  # into the sphere in the browser where it can spin; the id is per call as
  # a page can hold several.
  def globe_view(label, unit:, counted:, focus: nil)
    ids = %w[shade shine limb glow shadow].index_with do |name|
      "globe-#{name}-#{SecureRandom.hex(4)}"
    end
    size = 400
    middle = size / 2
    # Room around the sphere for its glow and the shadow under it.
    radius = middle - 24
    glow = radius + 12
    disc = ->(fill, **options) {
      tag.circle(cx: middle, cy: middle, r: radius, fill: fill, data: {globe_target: "disc"}, **options)
    }
    stops = ->(*list) {
      safe_join(list.map do |offset, color, opacity|
        tag.stop(offset: offset, "stop-color": color, "stop-opacity": opacity)
      end)
    }
    tag.div(data: {map_view_target: "globe"}) do
      safe_join([
        chart_tooltip(label: "#{label}, on a globe. Shift and the arrow keys turn it, the square brackets twist it, plus and minus zoom", class: "mx-auto max-w-sm") do
          tag.div(
            class: "relative cursor-grab touch-pan-y select-none active:cursor-grabbing",
            data: {
              controller: "globe",
              globe_focus_value: focus,
              action: "pointerdown->globe#grab pointermove->globe#drag pointerup->globe#release pointercancel->globe#release wheel->globe#wheel:!passive " \
                "pointerenter->globe#pause pointerleave->globe#resume focusin->globe#pause focusout->globe#resume turbo:morph@document->globe#reload"
            }
          ) do
            tag.svg(
              viewBox: "0 0 #{size} #{size}",
              role: "img",
              aria: {label: "#{label}, on a globe. Drag to turn it; twist two fingers or Shift and drag to rotate it."},
              class: "h-auto w-full",
              data: {globe_target: "svg", radius: radius}
            ) do
              safe_join([
                tag.defs do
                  safe_join([
                    tag.radialGradient(id: ids["shade"], cx: "50%", cy: "50%", r: "50%") do
                      stops.(["70%", "#eef3f8", 1], ["100%", "#d5dfea", 1])
                    end,
                    tag.radialGradient(id: ids["shine"], cx: "35%", cy: "30%", r: "70%") do
                      stops.(["0%", "#ffffff", 0.35], ["60%", "#ffffff", 0], ["100%", "#0f172a", 0.12])
                    end,
                    # Darker toward the rim, as a lit ball is, so the globe
                    # reads as round rather than as a disc.
                    tag.radialGradient(id: ids["limb"], cx: "50%", cy: "50%", r: "50%") do
                      stops.(["72%", "#0f172a", 0], ["100%", "#0f172a", 0.22])
                    end,
                    tag.radialGradient(id: ids["glow"], cx: "50%", cy: "50%", r: "50%") do
                      stops.(["#{(100.0 * radius / glow).round(1)}%", "#bae6fd", 0.7], ["100%", "#bae6fd", 0])
                    end,
                    tag.radialGradient(id: ids["shadow"], cx: "50%", cy: "50%", r: "50%") do
                      stops.(["0%", "#0f172a", 0.2], ["100%", "#0f172a", 0])
                    end
                  ])
                end,
                tag.ellipse(cx: middle, cy: middle + radius + 12, rx: radius * 0.6, ry: 7, fill: "url(##{ids["shadow"]})", data: {globe_target: "halo"}),
                tag.circle(cx: middle, cy: middle, r: glow, fill: "url(##{ids["glow"]})", data: {globe_target: "halo"}),
                disc.("url(##{ids["shade"]})"),
                tag.path(fill: "none", class: "stroke-slate-300/60", "stroke-width": 0.5, data: {globe_target: "graticule"}),
                tag.g(data: {globe_target: "countries"}),
                # Layered at dusk and deeper twilight, so night fades in as it does.
                tag.g(class: "pointer-events-none", fill: "#0f172a", "fill-opacity": 0.13) do
                  safe_join(3.times.map do
                    tag.path(data: {globe_target: "night"})
                  end)
                end,
                disc.("url(##{ids["shine"]})", class: "pointer-events-none"),
                disc.("url(##{ids["limb"]})", class: "pointer-events-none"),
                disc.("none", class: "pointer-events-none stroke-slate-300", "stroke-width": 1),
                tag.g(class: "pointer-events-none", fill: "#f59e0b", stroke: "#ffffff", "stroke-width": 0.5, "stroke-linejoin": "round", data: {globe_target: "spikes"})
              ])
            end
          end
        end,
        tag.div(class: "mt-2 flex flex-wrap items-center justify-center gap-x-3 gap-y-1 text-xs text-slate-500") do
          safe_join([
            (tag.span(class: "inline-flex items-center gap-1") do
              # Drawn as the globe draws a spike, so the key reads as the same mark.
              spike = tag.svg(width: 8, height: 14, viewBox: "0 0 8 14", fill: "#f59e0b", class: "shrink-0", aria: {hidden: true}) do
                safe_join([tag.path(d: "M2.2 13.5L4 4.4L5.8 13.5Z"), tag.circle(cx: 4, cy: 3, r: 1.9)])
              end
              safe_join([spike, "Spike height: #{unit.pluralize}"])
            end if counted),
            tag.span(class: "inline-flex items-center gap-1") do
              safe_join([tag.span(class: "h-2.5 w-4 rounded-sm bg-slate-900/30"), "Night, as of now"])
            end
          ])
        end
      ])
    end
  end

  # Shares rather than counts, so a drift in the audience shows as segments
  # growing or shrinking; inset by a gap so touching colours stay apart.
  def share_chart(shares, label:, y_title:, key_label: ->(key) {
    country_label(key)
  }, empty: "No views in this period.")
    named = shares[:keys]
    buckets = shares[:buckets]
    return tag.p(empty, class: "text-sm text-slate-500") if buckets.empty?

    keys = [[:other, SHARE_OTHER_FILL, SHARE_OTHER_COLOR], *named.zip(SHARE_FILLS, SHARE_COLORS)]
    slot = CHART_WIDTH.to_f / buckets.size
    gap = [slot * 0.2, 4].min
    # A bar of a long run of days is too thin to give any of itself to an outline.
    outline = slot < 12 ? 0 : 2
    bars = buckets.each_with_index.map do |(start, counts), index|
      total = counts.values.sum.to_f
      y = CHART_HEIGHT.to_f
      segments = keys.each_with_index.filter_map do |(key, fill, _), key_index|
        height = total.zero? ? 0 : counts.fetch(key, 0) / total * CHART_HEIGHT
        y -= height
        next if height.zero?

        tag.rect(
          x: (index * slot + gap / 2).round(2),
          y: y.round(2),
          width: (slot - gap).round(2),
          height: height.round(2),
          class: [fill, "chart-rise stroke-white transition-opacity"],
          "stroke-width": outline,
          "vector-effect": "non-scaling-stroke",
          # Other is drawn first but comes last in the legend.
          data: {series: (key_index - 1) % keys.size}
        )
      end
      # Other last so the readout lists countries in the legend's order.
      rows = keys.rotate.map do |key, _, color|
        count = counts.fetch(key, 0)
        {
          value: total.zero? ? "—" : "#{number_to_percentage(count / total * 100, precision: 1)} · #{number_with_delimiter(count)}",
          color: color,
          name: key == :other ? "Other" : key_label.(key)
        }
      end
      hit = tag.rect(
        x: (index * slot).round(2),
        y: 0,
        width: slot.round(2),
        height: CHART_HEIGHT,
        fill: "transparent",
        class: "hover:stroke-slate-900 data-active:stroke-slate-900",
        "stroke-width": 2,
        "vector-effect": "non-scaling-stroke",
        data: chart_tip(chart_point_label(start, shares[:unit]), rows)
      )
      safe_join([*segments, hit])
    end
    # Or a morph would keep some segments and add others, and only those added would grow.
    marks = tag.g(safe_join(bars), id: chart_mark_id("share", shares[:unit], named, buckets.to_a))
    tag.figure(class: "min-w-0", data: {controller: "series-highlight"}) do
      safe_join([
        share_legend(named, key_label),
        chart_tooltip(label: label) do
          tag.div(class: "flex") do
            safe_join([
              y_axis_block(y_title, %w[100% 50% 0%]),
              tag.svg(
                viewBox: "0 0 #{CHART_WIDTH} #{CHART_HEIGHT}",
                preserveAspectRatio: "none",
                role: "img",
                aria: {label: label},
                class: "h-32 min-w-0 flex-1"
              ) { marks }
            ])
          end
        end,
        x_axis(buckets.keys, format: DATE_AXIS_FORMATS[shares[:unit]]),
        axis_title(DATE_AXIS_TITLES.fetch(shares[:unit]), class: "mt-1 ml-14 text-center")
      ])
    end
  end

  def share_bucket_label(start, unit)
    case unit
    when :month then l(start, format: "%B %Y")
    when :year then start.strftime("%Y")
    else l(start)
    end
  end

  # A donut is judged at a glance, so the rest fold into Other, and the key
  # beside it gives every count and share so no figure rests on judging an
  # angle. Slices are cut short of each other so touching colours stay apart.
  def donut_chart(counts, label:, unit:, empty:)
    rows = counts.map { |key, count| [key.to_s, count.to_i] }.reject do |_, count|
      count.zero?
    end.sort_by { |key, count| [-count, key] }
    return tag.p(empty, class: "text-sm text-slate-500") if rows.empty?

    shown = rows.size > DONUT_SLICES ? rows.first(DONUT_SLICES - 1) : rows
    rest = rows.drop(shown.size)
    slices = shown.zip(WIDE_SHARE_COLORS, WIDE_SHARE_SWATCHES).map do |(name, count), color, swatch|
      [name, count, color, swatch]
    end
    slices << ["Other", rest.sum(&:last), SHARE_OTHER_COLOR, SHARE_OTHER_SWATCH] if rest.any?
    total = rows.sum(&:last).to_f
    share = ->(count) {
      number_to_percentage(count / total * 100, precision: 1)
    }
    radius = 40
    point = ->(turn) {
      [(50 + radius * Math.sin(turn * 2 * Math::PI)).round(3), (50 - radius * Math.cos(turn * 2 * Math::PI)).round(3)]
    }
    gap = slices.size > 1 ? 0.004 : 0
    start = 0.0
    arcs = slices.each_with_index.map do |(name, count, color, _), index|
      turn = count / total
      readings = [
        {
          value: number_with_delimiter(count),
          name: unit.pluralize(count).upcase_first,
          color: color
        },
        {value: share.(count), name: "Share"}
      ]
      readings += rest.map do |key, held|
        {value: number_with_delimiter(held), name: key}
      end if name == "Other"
      data = chart_tip(name, readings).merge(
        series: index,
        series_arc: "",
        action: ("click->series-highlight#toggle" if slices.size > 1)
      )
      mark = if slices.size == 1
        tag.circle(cx: 50, cy: 50, r: radius, data: data, **donut_stroke(color))
      else
        inset = [gap, turn / 4].min
        (x0, y0), (x1, y1) = point.(start + inset), point.(start + turn - inset)
        tag.path(d: "M#{x0} #{y0}A#{radius} #{radius} 0 #{turn - 2 * inset > 0.5 ? 1 : 0} 1 #{x1} #{y1}", data: data, **donut_stroke(color))
      end
      start += turn
      mark
    end
    tag.figure(class: "flex min-w-0 flex-wrap items-center gap-x-6 gap-y-4", data: {controller: "series-highlight"}) do
      safe_join([
        chart_tooltip(label: label, class: "relative mx-auto size-36 shrink-0") do
          safe_join([
            tag.svg(viewBox: "0 0 100 100", role: "img", aria: {label: label}, class: "chart-sweep size-36") do
              safe_join(arcs)
            end,
            tag.div(class: "pointer-events-none absolute inset-0 flex flex-col items-center justify-center", aria: {hidden: true}) do
              safe_join([
                tag.span(short_count(total.to_i, class: "pointer-events-auto"), class: "text-lg font-semibold text-slate-900 tabular-nums"),
                tag.span(unit.pluralize(total), class: "text-xs text-slate-500")
              ])
            end
          ])
        end,
        tag.ul(class: "min-w-48 flex-1 space-y-1.5 text-sm") do
          safe_join(slices.each_with_index.map do |(name, count, _, swatch), index|
            row = safe_join(
              [
                tag.span(class: "size-2.5 shrink-0 rounded-sm #{swatch}", aria: {hidden: true}),
                tag.span(name, class: "min-w-0 flex-1 truncate font-medium text-slate-700 group-aria-pressed:font-semibold group-aria-pressed:text-slate-900"),
                tag.span(short_count(count), class: "tabular-nums text-slate-600"),
                tag.span(share.(count), class: "w-14 shrink-0 text-right tabular-nums text-slate-900")
              ],
              " "
            )
            next tag.li(row, class: "flex items-center gap-2") if slices.one?

            tag.li(series_toggle(
              row,
              name,
              index,
              class: "group flex w-full items-center gap-2 text-left"
            ))
          end)
        end
      ])
    end
  end

  # One track for every step, so each reads as a share of the first rather
  # than of the step before. Steps are counted apart and one can exceed the
  # one before, so only a loss is marked. The figures get a fixed column, so
  # every track starts and ends in line however wide its figures are.
  # Grouped steps are never set against another group's, since an entry
  # reaches one whether or not it reached the other.
  def funnel_chart(steps, label:, unit:, previous: nil, previous_name: nil)
    groups = steps.map { |step| step.group if step.respond_to?(:group) }
    steps = steps.map { |step| step.to_a.first(2) }
    previous = previous&.map { |step| step.to_a.first(2) }
    first = steps.first&.last.to_i
    # Against the largest step rather than the first, so a first step that
    # wasn't recorded doesn't leave every later bar empty.
    widest = steps.map { |_, count| count.to_i }.max.to_i
    width = ->(count) {
      widest.zero? ? 0 : (count.to_f / widest * 100).clamp(0, 100).round(2)
    }
    share = ->(count) { (count.to_f / first * 100).round(2) if first.positive? }
    chart_tooltip(label: label) do
      tag.ol(class: "space-y-1 text-sm") do
        safe_join(steps.each_with_index.map do |(name, count), index|
          group = groups[index]
          from = (0...index).select { |other| groups[other] == group }.max ||
                   (0...index).select { |other| groups[other].nil? }.max
          before = steps[from].last if from
          lost = before - count if before && count < before
          earlier = previous[index].last if previous
          readings = if earlier
            compared_readings(
              unit.pluralize(count).upcase_first,
              number_with_delimiter(count),
              number_with_delimiter(earlier),
              previous_name,
              color: BAR_COLOR,
              current_value: count,
              before_value: earlier
            )
          else
            [
              {
                value: number_with_delimiter(count),
                name: unit.pluralize(count).upcase_first,
                color: BAR_COLOR
              }
            ]
          end
          readings << {
            value: number_to_percentage(share.(count), precision: 0),
            name: "Share of #{steps.first.first.downcase}"
          } if index.positive? && first.positive?
          readings << {
            value: "−#{number_with_delimiter(lost)}",
            name: "Lost since #{steps[from].first.downcase}"
          } if lost
          tag.li(class: "grid grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)_6rem] items-center sm:grid-cols-[minmax(0,9rem)_1fr_6rem] gap-3 rounded px-1 transition-colors has-data-active:bg-slate-100") do
            parts = []
            if group && groups[index - 1] != group
              parts << tag.span(group, class: "col-span-full pt-2 pb-0.5 text-xs font-medium text-slate-500")
            end
            parts << tag.span(name, class: ["truncate font-medium", ("pl-3" if group)])
            parts << tag.div(class: "relative flex h-6 justify-center", data: chart_tip([group, name].compact.join(": "), readings)) do
              safe_join([
                tag.span(class: "absolute inset-0 rounded-sm bg-slate-200"),
                tag.span(class: "chart-spread relative h-full origin-center rounded-sm bg-slate-600", style: "width: #{width.(count)}%")
              ])
            end
            parts << tag.span(class: "text-right whitespace-nowrap tabular-nums") do
              figures = [short_count(count)]
              if lost
                figures << tag.span(" −#{number_to_percentage(lost * 100.0 / before, precision: 0)}", class: "text-xs text-red-700")
              end
              if earlier
                figures << row_change(count, earlier, CompareHelper::MORE_IS_BETTER)
              end
              safe_join(figures)
            end
            safe_join(parts, " ")
          end
        end)
      end
    end
  end

  # Each row's whole along one bar, so rows of different sizes compare by
  # share; the parts sit a surface gap apart so neighbours stay told apart.
  # The readout gives each part's count, since the bar shows only shares.
  def split_bars(rows, parts:, label:, links: {})
    columns = "grid grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] gap-x-3 sm:grid-cols-[minmax(0,14rem)_1fr]"
    tag.figure(class: "min-w-0", data: {controller: "series-highlight"}) do
      safe_join([
        swatch_legend(parts),
        chart_tooltip(label: label) do
          tag.ul(class: "grid text-xs") do
            safe_join(rows.map do |name, counts|
              total = counts.sum.to_f
              readings = parts.zip(counts).map do |(part, color), count|
                {
                  value: total.zero? ? "—" : "#{number_to_percentage(count / total * 100, precision: 1)} · #{number_with_delimiter(count)}",
                  name: part,
                  color: color
                }
              end
              # On the bar alone, so the name and the axis don't open the readout.
              tag.li(class: [columns, "min-h-8 rounded px-1 transition-colors has-data-active:bg-slate-100"]) do
                safe_join([
                  chart_row_name(name, links[name], class: "self-center"),
                  tag.div(
                    class: "chart-spread flex h-5 gap-0.5 self-center overflow-hidden rounded-sm",
                    aria: {hidden: true},
                    data: chart_tip(name, readings)
                  ) do
                    next tag.span("None yet", class: "text-slate-400") if total.zero?

                    safe_join(parts.zip(counts).each_with_index.filter_map do |((_, color), count), index|
                      next unless count.positive?

                      tag.span(
                        class: "transition-opacity",
                        style: "width: #{(count / total * 100).round(2)}%; background-color: #{color}",
                        data: {series: index}
                      )
                    end)
                  end
                ])
              end
            end)
          end
        end,
        tag.div(class: [columns, "px-1"], aria: {hidden: true}) do
          safe_join([
            tag.span,
            value_axis([0, 50, 100], format: ->(tick) { "#{tick}%" }) do |tick|
              tick
            end
          ])
        end
      ])
    end
  end

  # One height for every row, or one whose cells are all plain text would
  # come out shorter than the shaded rows around it.
  HEAT_TABLE_CLASS = "w-full text-xs [&_tbody_tr]:h-7"

  def heat_table_class
    "border-collapse #{HEAT_TABLE_CLASS}"
  end

  # A day with nothing can take its own shade, so white doesn't read as a gap
  # in a calendar.
  def heat_cell(text, value, max, tip:, empty: nil, rounded: "rounded", height: "h-6", **options)
    shade = empty && value.to_f.zero? ? empty : heat_class(value, max)
    # Centred with flex rather than text-center alone, since callers give cells a fixed height the line doesn't fill.
    tag.div(
      text,
      class: [rounded, "flex items-center justify-center px-1 py-1 text-center tabular-nums hover:ring-2 hover:ring-slate-900 data-active:ring-2 data-active:ring-slate-900",
        height, shade, options[:class]],
      data: tip.merge(tip_above: "")
    )
  end

  def share_bar(parts, label:, height: "h-3")
    chart_tooltip(label: label) do
      tag.div(class: ["chart-spread flex overflow-hidden rounded-full bg-slate-100", height], role: "img", aria: {label: label}) do
        safe_join(parts.filter_map do |name, share, color, readings|
          next unless share.positive?

          tag.span(
            class: "h-full transition-opacity hover:opacity-75 data-active:opacity-75",
            style: "width: #{(share * 100).round(2)}%; background-color: #{color}",
            data: chart_tip(name, readings)
          )
        end)
      end
    end
  end

  def meter(part, whole, label:, size: "h-2.5")
    share = whole.to_i.zero? ? 0 : part.to_f / whole * 100
    tag.div(
      class: [size, "overflow-hidden rounded-full bg-slate-200"],
      role: "meter",
      aria: {
        label: label,
        valuenow: share.round(1),
        valuemin: 0,
        valuemax: 100
      }
    ) do
      tag.div(class: "chart-fill bg-progress-striped h-full rounded-full", style: "width: #{share.round(1)}%")
    end
  end

  # Banded at a figure's own limits, so where it falls reads as good,
  # middling or poor at a glance. The scale runs half as far again past
  # poor, so a very slow page's mark still sits inside.
  def threshold_meter(value, good:, poor:, label:)
    top = poor * 1.5
    at = ->(figure) { (figure.to_f / top * 100).clamp(0, 100).round(2) }
    tag.div(class: "relative h-2.5", role: "meter", aria: {
      label: label,
      valuenow: value,
      valuemin: 0,
      valuemax: top
    }) do
      safe_join([
        tag.div(class: "absolute inset-0 flex overflow-hidden rounded-full", aria: {hidden: true}) do
          safe_join([
            tag.span(class: "bg-emerald-200", style: "width: #{at.(good)}%"),
            tag.span(class: "bg-amber-200", style: "width: #{(at.(poor) - at.(good)).round(2)}%"),
            tag.span(class: "flex-1 bg-red-200")
          ])
        end,
        tag.span(
          class: "chart-mark absolute -inset-y-1 w-1 -translate-x-1/2 rounded-full bg-slate-900 ring-2 ring-white",
          style: "left: #{at.(value)}%",
          aria: {hidden: true}
        )
      ])
    end
  end

  private

  # The overlay is HTML because the stretched SVG would squash round marks
  # out of shape.
  def chart_frame(keys, max, label, y_title:, x_title: nil, crosshair: false, lines: false, per: :day, overlay: nil, left: true, right: nil, zoom: true)
    max = [max.to_f, 1].max
    x_title ||= DATE_AXIS_TITLES.fetch(per) if keys.first.respond_to?(:strftime)
    tag.figure(class: "min-w-0") do
      safe_join([
        chart_tooltip(label: label, crosshair: crosshair) do
          tag.div(class: "flex") do
            parts = []
            if left
              parts << y_axis_block(y_title, [compact_number(max), compact_number(max / 2.0), "0"])
            end
            parts << tag.div(class: ["relative min-w-0 flex-1", (zoom_cursor(keys, per) if zoom)], data: ({controller: "chart-motion"} if lines)) do
              safe_join([
                tag.svg(
                  viewBox: "0 0 #{CHART_WIDTH} #{CHART_HEIGHT}",
                  preserveAspectRatio: "none",
                  role: "img",
                  aria: {label: label},
                  class: "block h-32 w-full overflow-visible"
                ) do
                    safe_join([grid_lines, yield(max)])
                  end,
                overlay&.call(max)
              ].compact)
            end
            parts << right
            safe_join(parts)
          end
        end,
        x_axis(keys, format: DATE_AXIS_FORMATS[per], lines: lines, per: per, inset: [(left ? "ml-14" : "ml-0"), ("mr-14" if right)]),
        axis_title(x_title, class: [(left ? "ml-14" : "ml-0"), ("mr-14" if right), "mt-1 text-center"])
      ])
    end
  end

  # Cut short so a long name never pushes the figure off the row; the row's
  # own readout carries the whole of it.
  def chart_row_name(name, url, **options)
    classes = ["truncate font-medium text-slate-700", options[:class]]
    return tag.span(name, class: classes) unless url

    link_to(name, url, class: [*classes, "hover:text-slate-900 hover:underline"])
  end

  # So a morph leaves lines whose figures haven't changed alone, and only new
  # ones grow. Points can't tell them apart, since a shared scale moves them
  # when a line joins it.
  def chart_mark_id(*parts)
    digest = Digest::MD5.hexdigest(parts.to_json).first(12)
    @chart_mark_ids ||= Hash.new(0)
    repeat = @chart_mark_ids[digest] += 1
    id_parts = ["chart", digest]
    id_parts << repeat if repeat > 1
    id_parts.join("-")
  end

  # Where low is better the scale starts at the top, so a line rising from the
  # bottom would seem to start at its worst.
  def measure_growth(measure)
    measure.inverted ? "chart-fall" : "chart-rise"
  end

  # A thick stroke rather than a filled wedge, so the hole needs no second
  # shape.
  def donut_stroke(color)
    {
      fill: "none",
      stroke: color,
      "stroke-width": 16,
      class: "transition-[stroke-width,opacity] data-action:cursor-pointer hover:[stroke-width:19] hover:opacity-90 data-active:[stroke-width:19] data-active:opacity-90"
    }
  end

  def axis_title(text, **options)
    tag.p(text, class: ["text-xs font-medium text-slate-500", options[:class]], style: options[:style], aria: {hidden: true})
  end

  # Turned to run up the axis so it takes a column's width rather than a
  # row's height, and cut short rather than stretch the chart.
  def y_axis_title(text, color: nil, tall: false)
    tag.div(class: ["flex w-4 shrink-0 items-center justify-center", tall ? "h-56" : "h-32"], aria: {hidden: true}) do
      tag.span(
        text,
        style: ("color: #{color}" if color),
        class: ["truncate text-xs font-medium text-slate-500 [writing-mode:vertical-rl] rotate-180", tall ? "max-h-56" : "max-h-32"]
      )
    end
  end

  # Round steps, so the axis reads in round numbers whatever the largest
  # value is; whole and never under one, since what's ranked are counts.
  def axis_scale(max)
    max = [max.to_f, 1.0].max
    raw = max / 4
    magnitude = 10.0**Math.log10(raw).floor
    step = [
      [1, 2, 2.5, 5, 10].map { |factor| factor * magnitude }.find do |candidate|
        candidate >= raw && (candidate % 1).zero?
      end,
      1.0
    ].max
    [step, (max / step).ceil * step]
  end

  # Compared only when there is a period to compare with, so a figure never
  # shows a made-up change.
  def map_reading(name, count, before, previous_name)
    return [{value: number_with_delimiter(count), name: name}] unless before

    compared_readings(name, number_with_delimiter(count), number_with_delimiter(before), previous_name, current_value: count, before_value: before)
  end

  def map_fill(count, max)
    return MAP_EMPTY_FILL if count.zero?

    MAP_FILLS[map_band(count, max)]
  end

  # So the eye lands on the busiest countries before the rest fill in around them.
  def map_delay(count, max)
    (count.zero? ? MAP_FILLS.size : MAP_FILLS.size - 1 - map_band(count, max)) * MAP_BAND_DELAY
  end

  def map_band(count, max)
    [(Math.log(count + 1) / Math.log(max + 1) * (MAP_FILLS.size - 1)).round, MAP_FILLS.size - 1].min
  end

  # Outlined rather than filled, since the fill already says how many; a
  # country with none in either period is left plain.
  def map_outline(count, before)
    return ["stroke-white", 0.5] if count == before

    [count > before ? "stroke-emerald-600" : "stroke-red-600", 1.5]
  end

  def map_legend(max, unit, compared: false)
    return "".html_safe if max.zero?

    tag.div(class: "mt-2 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-slate-500") do
      safe_join([
        *(compared ? [["ring-emerald-600", "Up on the period compared with"], ["ring-red-600", "Down on it"]] : []).map do |ring, text|
          tag.span(class: "inline-flex items-center gap-1") do
            safe_join([tag.span(class: "h-2.5 w-4 rounded-sm bg-white ring-2 #{ring}"), text])
          end
        end,
        tag.span(class: "inline-flex items-center gap-1") do
          safe_join([tag.span(class: "h-2.5 w-4 rounded-sm bg-[#f0efec] ring-1 ring-slate-200"), "None"])
        end,
        tag.span(class: "inline-flex items-center gap-1") do
          safe_join([
            "1",
            tag.span(class: "flex", aria: {hidden: true}) do
              safe_join(MAP_SWATCHES.map do |swatch|
                tag.span(class: "h-2.5 w-4 #{swatch}")
              end)
            end,
            "#{compact_number(max)} #{unit.pluralize}"
          ])
        end
      ])
    end
  end

  def share_legend(keys, key_label)
    entries = keys.zip(SHARE_SWATCHES).map do |key, swatch|
      [key_label.(key), swatch]
    end + [["Other", SHARE_OTHER_SWATCH]]
    tag.ul(class: "mb-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600") do
      safe_join(entries.each_with_index.map do |(name, swatch), index|
        legend_item(
          [tag.span(class: "size-2.5 rounded-sm #{swatch}"), name],
          name,
          index,
          selectable: entries.size > 1
        )
      end)
    end
  end

  # Plain where there's a single series, as picking it out would fade nothing.
  def legend_item(key, name, index, selectable:)
    key = safe_join(key)
    if selectable
      key = series_toggle(
        key,
        name,
        index,
        class: "inline-flex items-center gap-1.5"
      )
    end
    tag.li(key, class: "inline-flex items-center gap-1.5")
  end

  def series_toggle(key, name, index, **options)
    tag.button(
      key,
      type: "button",
      title: "Pick out #{name}; pick others to compare",
      aria: {pressed: false},
      class: [
        "cursor-pointer rounded transition-opacity hover:text-slate-900 aria-pressed:font-semibold aria-pressed:text-slate-900",
        options[:class]
      ],
      data: {
        series: index,
        series_highlight_target: "toggle",
        action: "click->series-highlight#toggle mouseenter->series-highlight#preview mouseleave->series-highlight#restore"
      }
    )
  end

  def chart_legend(series, selectable: false, events: nil, joined: false)
    tag.ul(class: "mb-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600") do
      event_key = tag.li(class: "inline-flex items-center gap-1.5") do
        safe_join([marker_svg(EVENT_MARKER, EVENT_COLOR, size: 10), events])
      end if events
      parts = [
        *series.each_with_index.map do |line, index|
          swatch =
            if line.marker
              marker_svg(line.marker, line.color || LINE_COLORS.fetch(index, LINE_COLORS.last), size: 10, opacity: (EARLIER_OPACITY if line.against))
            else
              tag.svg(width: 18, height: 6, aria: {hidden: true}, class: (line_class(index) unless line.color), style: ("opacity: #{EARLIER_OPACITY}" if line.against)) do
                tag.line(
                  x1: 0,
                  x2: 18,
                  y1: 3,
                  y2: 3,
                  stroke: line.color || "currentColor",
                  "stroke-width": 2,
                  "stroke-dasharray": line.dasharray,
                  "stroke-linecap": ("round" if line.dotted)
                )
              end
            end
          legend_item(
            [swatch, line.name],
            line.name,
            index,
            selectable: selectable
          )
        end
      ]
      parts << join_key if joined
      parts << event_key
      safe_join(parts)
    end
  end

  # Drawn like the joins, faint and dashed, so it's matched to them by look.
  def join_key(tag_name = :li)
    swatch = tag.svg(width: 18, height: 6, aria: {hidden: true}) do
      tag.line(
        x1: 0,
        x2: 18,
        y1: 3,
        y2: 3,
        stroke: LINE_COLORS.first,
        "stroke-width": 2,
        "stroke-dasharray": "4 3",
        "stroke-opacity": UNSHOWN_OPACITY
      )
    end
    content_tag(tag_name, class: "inline-flex items-center gap-1.5") do
      safe_join([swatch, "Joined where there's no figure"])
    end
  end

  # Drawn like a time chart's x axis, so bars across sit on a line with
  # ticks and their labels and title keep the same distances from it.
  def value_axis(ticks, format: method(:compact_number))
    tag.div(class: "relative h-5.5 border-t border-slate-300 text-xs text-slate-400 tabular-nums") do
      safe_join(ticks.flat_map do |tick|
        left = yield(tick)
        [tag.span(format.(tick), style: "left: #{left}%", class: "absolute top-1.5 -translate-x-1/2 whitespace-nowrap"),
         tag.span(class: "absolute top-0 h-1 w-px bg-slate-300", style: "left: #{left}%")]
      end)
    end
  end

  # A fixed width, so the x axis lines up under every chart, with the title
  # pressed against the labels so it sits as far from them as the x title
  # does from its own; the spare room goes to the outside.
  def y_axis_block(title, labels, side: :left, color: nil, tall: false)
    left = side == :left
    parts = [y_axis_title(title, color: color, tall: tall), y_axis(labels, side: side, color: color, tall: tall)]
    tag.div(class: ["flex w-14 shrink-0 gap-1.5", left ? "justify-end" : "justify-start"]) do
      safe_join(left ? parts : parts.reverse)
    end
  end

  # Ticks sit on the gridlines rather than the labels, so each one points at
  # the exact height its label names.
  def y_axis(labels, side: :left, color: nil, tall: false)
    left = side == :left
    tag.div(
      class: ["relative flex shrink-0 flex-col justify-between text-xs whitespace-nowrap tabular-nums", tall ? "h-56" : "h-32", ("text-slate-400" unless color),
        left ? "border-r border-slate-300 pr-2 text-right" : "border-l border-slate-300 pl-2 text-left"],
      style: ("color: #{color}" if color),
      aria: {hidden: true}
    ) do
      safe_join([
        *labels.map { |text| tag.span(text) },
        *%w[top-0 top-1/2 bottom-0].map do |place|
          tag.span(class: "absolute #{left ? "-right-px" : "-left-px"} #{place} h-px w-1.5 bg-slate-300")
        end
      ])
    end
  end

  def measure_top(measure)
    round_top([*measure.values, *measure.previous].compact.max.to_f, whole: measure.whole)
  end

  # Titled and labelled in its line's colour, which is all that ties an axis
  # to its line once there are several.
  def measure_axis(measure, top, side:, outer:, tall: true)
    labels = [top, top / 2.0, 0].map { |value| measure.tick.(value) }
    labels.reverse! if measure.inverted
    tag.div(class: ["shrink-0", outer ? "hidden sm:flex" : "flex", ("ml-1" if side == :right && outer), ("mr-1" if side == :left && outer)]) do
      y_axis_block(measure.name, labels, side: side, color: measure.color, tall: tall)
    end
  end

  # Rounded up to a step a reader can halve in their head, at any size,
  # since a rate's scale runs well below one. A count's top halves to a
  # whole number, since half a click can't happen.
  def round_top(max, whole: false)
    return whole ? 2.0 : 1.0 unless max.positive?

    magnitude = 10.0**Math.log10(max).floor
    factors = if !whole then [1, 2, 2.5, 5, 10]
    elsif magnitude < 10 then [2, 4, 6, 8, 10]
    else [1, 2, 4, 6, 8, 10]
    end
    magnitude = [magnitude, 1].max if whole
    # The tolerance stops float error bumping an exact step up to the next.
    factors.map { |factor| factor * magnitude }.find do |candidate|
      candidate >= max * (1 - 1e-9)
    end
  end

  # A day without data breaks the line, so a missing import doesn't read as
  # a day with nothing in it.
  def line_runs(values)
    values.each_with_index.chunk_while { |(a, _), (b, _)| !a.nil? && !b.nil? }.reject do |run|
      run.first.first.nil?
    end
  end

  # Joined wherever a figure was expected but is missing, a missing sync
  # included, so the trend still reads across it; the readout says which
  # it was. Never before the first figure or past the last, so a line still
  # starts and stops where its figures do.
  def gap_joins(values)
    known = values.each_with_index.reject { |value, _| value.nil? }
    known.each_cons(2).select { |(_, from), (_, to)| to - from > 1 }
  end

  def missing_reading(unshown, index)
    unshown&.at(index) ? "Not shown" : "No data"
  end

  # Categories get every label since each bar is its own bucket. A date
  # label is pinned inside only where centring would cut it off at the
  # card's edge, so a few weeks or months still sit under their points; its
  # tick stays on the mark so a pinned label still points at its point.
  CATEGORY_LABELS_FLAT = 6
  CATEGORY_LABEL_LENGTH_FLAT = 5

  def x_axis(keys, format: nil, inset: "ml-14", lines: false, per: nil)
    return "".html_safe if keys.empty?

    unless keys.first.respond_to?(:strftime)
      # Past this many, or a name this long, they run into each other, so they stand upright.
      upright = keys.size > CATEGORY_LABELS_FLAT || keys.any? do |key|
        key.to_s.size > CATEGORY_LABEL_LENGTH_FLAT
      end
      return tag.div(
        class: ["relative flex border-t border-slate-300 pt-1.5 text-xs text-slate-400", inset],
        aria: {hidden: true}
      ) do
        safe_join([
          *keys.map do |key|
            if upright
              tag.span(class: "flex flex-1 justify-center") do
                tag.span(key.to_s, class: "max-h-24 truncate [writing-mode:vertical-rl] rotate-180")
              end
            else
              tag.span(key.to_s, class: "flex-1 truncate text-center")
            end
          end,
          *keys.each_index.map { |index| x_tick(index, keys.size) }
        ])
      end
    end

    format ||= keys.first.year == keys.last.year ? "%-d %b" : "%-d %b %Y"
    day_of_hours = per == :hour && keys.map(&:to_date).uniq.one?
    format = "%H:00" if day_of_hours
    ticks = day_of_hours ? hour_tick_indexes(keys) : tick_indexes(keys.size)
    # Six dates run into each other on a phone; both ends are kept so the
    # chart says where it starts and where it ends.
    narrow = if ticks.size <= 3 then ticks
    elsif ticks.size.odd? then ticks.each_slice(2).map(&:first)
    else
      shown_ticks = [ticks.first]
      shown_ticks << ticks[ticks.size / 2 - 1] if ticks.size > 4
      shown_ticks << ticks.last
      shown_ticks
    end
    tag.div(class: ["relative h-5.5 border-t border-slate-300 text-xs text-slate-400", inset], aria: {hidden: true}) do
      safe_join(ticks.flat_map do |index|
        center = x_percent(index, keys.size, lines)
        pinned = if center < EDGE_LABEL_ROOM then :left elsif center > 100 - EDGE_LABEL_ROOM then :right end
        position = {left: "left: 0%", right: "right: 0%"}.fetch(pinned, "left: #{center}%")
        hidden = ("max-sm:hidden" unless narrow.include?(index))
        [
          tag.span(
            l(keys[index], format: format),
            style: position,
            class: ["absolute top-1.5 whitespace-nowrap", ("-translate-x-1/2" unless pinned), hidden]
          ),
          x_tick(index, keys.size, lines: lines, class: hidden)
        ]
      end)
    end
  end

  # Every gap is the same whole number of hours, from the first multiple of
  # the step, so labels land on round hours.
  def hour_tick_indexes(keys)
    step = HOUR_STEPS.find { |hours| keys.size / hours < MAX_TICKS } ||
             HOUR_STEPS.last
    first = keys.index { |key| (key.hour % step).zero? }
    if first
      with_start(first.step(keys.size - 1, step).to_a, step)
    else
      tick_indexes(keys.size)
    end
  end

  def x_tick(index, size, lines: false, **options)
    tag.span(class: ["absolute top-0 h-1 w-px bg-slate-300", options[:class]], style: "left: #{x_percent(index, size, lines)}%")
  end

  # Bars each fill a slot, so they're marked at its middle; lines run from
  # axis to axis, so their first and last points sit on the axes.
  def x_percent(index, size, lines)
    if lines
      (point_x(index, size) / CHART_WIDTH * 100).round(2)
    else
      ((index + 0.5) / size * 100).round(2)
    end
  end

  # A lone point has no line to run, so it's centred.
  def point_x(index, size)
    if size > 1
      (index * CHART_WIDTH.to_f / (size - 1)).round(2)
    else
      CHART_WIDTH / 2.0
    end
  end

  # Reaches halfway to each neighbour, so the nearest point is the one read;
  # the ends stop at the axes.
  def point_hit(index, size)
    half = size > 1 ? CHART_WIDTH.to_f / (size - 1) / 2 : CHART_WIDTH / 2.0
    from = [point_x(index, size) - half, 0.0].max
    to = [point_x(index, size) + half, CHART_WIDTH].min
    {x: from.round(2), width: (to - from).round(2)}
  end

  # A whole number of points apart, so the gaps between labels match. When
  # no step reaches both ends they're counted back from the latest, the point
  # most often looked for, and the start is still labelled so the chart says
  # where it begins.
  def tick_indexes(size)
    last = size - 1
    return [0] if last.zero?

    shortest = (last / (MAX_TICKS - 1.0)).ceil
    step = (shortest..last).find do |gap|
      (last % gap).zero? && last / gap + 1 >= MIN_TICKS
    end
    if step
      0.step(last, step).to_a
    else
      with_start(last.step(0, -shortest).to_a.reverse, shortest)
    end
  end

  # A label under half a step from the start would run into the start's.
  def with_start(ticks, step)
    return ticks if ticks.first.zero?

    [0, *(ticks.first < step / 2.0 ? ticks.drop(1) : ticks)]
  end

  # No zero line, because the x axis border beneath already draws one.
  def grid_lines
    safe_join([0, CHART_HEIGHT / 2].map do |y|
      tag.line(x1: 0, x2: CHART_WIDTH, y1: y, y2: y, stroke: "currentColor", class: "text-slate-200", "vector-effect": "non-scaling-stroke")
    end)
  end

  # Hit areas are the full column height, so a short bar is as easy to hover
  # as a tall one.
  def bar_marks(points, max, unit, per, events = {}, event_name = nil, unsettled: nil, previous: nil, previous_name: nil, metric: nil, zoom: true)
    slot = CHART_WIDTH.to_f / [points.size, 1].max
    gap = [slot * 0.2, 2].min
    earlier = previous && previous_chart_keys(points.map(&:first), per)
    bars = points.each_with_index.map do |(key, value), index|
      height = value.to_f / max * CHART_HEIGHT
      reading = if value.nil?
        "No data"
      else
        "#{number_with_delimiter(value)}#{unit}"
      end
      title = time_tip_title(key, per, index, previous)
      rows = [
        {
          **compared_name(metric, key, per, previous),
          value: reading,
          color: BAR_COLOR
        }
      ]
      if previous
        before = previous[index]
        rows.first.merge!(change: compare_change(value, before), tone: (value <=> before if value && before)).compact!
        rows << {
          **compared_name(metric, earlier&.at(index), per, true, previous_name),
          value: before.nil? ? "No data" : "#{number_with_delimiter(before)}#{unit}",
          color: BAR_COLOR,
          dotted: true,
          earlier: true
        }
      end
      rows += events.fetch(key, []).map do |name|
        {
          name: event_name,
          value: name,
          color: EVENT_COLOR,
          marker: EVENT_MARKER
        }
      end
      tag.g(class: "group", data: chart_tip(title, rows, note: unsettled_note(key, per, unsettled), key: (zoom_key(key, per) if zoom))) do
        safe_join([
          tag.rect(x: (index * slot).round(2), y: 0, width: slot.round(2), height: CHART_HEIGHT, fill: "transparent"),
          tag.rect(
            x: (index * slot + gap / 2).round(2),
            y: (CHART_HEIGHT - height).round(2),
            width: (slot - gap).round(2),
            height: height.round(2),
            class: "chart-rise fill-slate-600 transition-colors group-hover:fill-slate-900 group-data-active:fill-slate-900"
          )
        ])
      end
    end
    tag.g(safe_join(bars), id: chart_mark_id(metric, per, points))
  end

  # Parts are inset by a gap, so touching colours stay apart; a day with no
  # data has no bar and no readout, so it isn't read as a day of none.
  def stacked_marks(keys, series, max, per, titles = nil, unsettled: nil, previous: nil, previous_name: nil, line: nil, line_top: nil, total_name: nil)
    slot = CHART_WIDTH.to_f / [keys.size, 1].max
    gap = [slot * 0.2, 2].min
    earlier = previous && previous_chart_keys(keys, per)
    bars = keys.each_with_index.filter_map do |key, index|
      if series.all? { |part| part.values[index].nil? } &&
        previous&.at(index).nil? &&
        line&.values&.at(index).nil?
        next
      end

      y = CHART_HEIGHT.to_f
      parts = series.each_with_index.filter_map do |part, part_index|
        height = [part.values[index].to_f, 0].max / max * CHART_HEIGHT
        y -= height
        next if height.zero?

        tag.rect(
          x: (index * slot + gap / 2).round(2),
          y: y.round(2),
          width: (slot - gap).round(2),
          height: height.round(2),
          fill: part.color,
          class: "chart-rise stroke-white transition-opacity",
          "stroke-width": 1,
          "vector-effect": "non-scaling-stroke",
          data: {series: part_index}
        )
      end
      # A part not recorded beside others that were reads as unknown, not as none.
      rows = series.map do |part|
        value = part.values[index]
        {
          value: value.nil? ? "No data" : number_with_delimiter(value.to_i),
          **compared_name(part.name, key, per, previous),
          color: part.color
        }
      end
      if line
        value = line.values[index]
        rows << {
          value: value.nil? ? "No data" : line.reading.(value),
          **compared_name(line.name, key, per, previous),
          color: line.color,
          y: (((1 - value.to_f / [line_top.to_f, 1].max) * CHART_HEIGHT).round(2) unless value.nil?)
        }.compact
      end
      total = series.sum { |part| part.values[index].to_i }
      if previous
        before = previous[index]
        rows << {
          value: number_with_delimiter(total),
          **compared_name(total_name || "Total", key, per, true),
          color: BAR_COLOR,
          change: compare_change(total, before),
          tone: (total <=> before if before)
        }.compact
        rows << {
          value: before.nil? ? "No data" : number_with_delimiter(before),
          **compared_name(total_name || "Total", earlier&.at(index), per, true, previous_name),
          color: BAR_COLOR,
          dotted: true,
          earlier: true
        }
      elsif total_name
        rows << {
          value: number_with_delimiter(total),
          **compared_name(total_name, key, per, previous),
          color: BAR_COLOR
        }
      end
      tag.g(class: "group", data: chart_tip(titles&.at(index) || time_tip_title(key, per, index, previous), rows, note: unsettled_note(key, per, unsettled), key: zoom_key(key, per))) do
        safe_join([
          tag.rect(
            x: (index * slot).round(2),
            y: 0,
            width: slot.round(2),
            height: CHART_HEIGHT,
            fill: "transparent",
            class: "transition-colors group-hover:fill-slate-900/5 group-data-active:fill-slate-900/5"
          ),
          *parts
        ])
      end
    end
    tag.g(safe_join(bars), id: chart_mark_id(per, keys, series.map do |part|
      [part.name, part.values]
    end))
  end

  def event_legend(name)
    tag.ul(class: "mb-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600") do
      tag.li(class: "inline-flex items-center gap-1.5") do
        safe_join([marker_svg(EVENT_MARKER, EVENT_COLOR, size: 10), name])
      end
    end
  end

  def swatch_legend(entries, dotted: nil, joined: false)
    dotted_key = if dotted
      tag.li(class: "inline-flex items-center gap-1.5") do
        line = tag.svg(width: 18, height: 6, aria: {hidden: true}) do
          tag.line(x1: 1, x2: 17, y1: 3, y2: 3, stroke: BAR_COLOR, "stroke-width": 2, "stroke-dasharray": "0 4", "stroke-linecap": "round")
        end
        safe_join([line, dotted])
      end
    end
    tag.ul(class: "mb-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-slate-600") do
      parts = [
        *entries.each_with_index.map do |(name, color, line), index|
          swatch = if line
            tag.svg(width: 18, height: 6, aria: {hidden: true}) do
              tag.line(x1: 0, x2: 18, y1: 3, y2: 3, stroke: color, "stroke-width": 2)
            end
          else
            tag.span(class: "size-2.5 rounded-sm", style: "background-color: #{color}")
          end
          legend_item([swatch, name], name, index, selectable: entries.size > 1)
        end
      ]
      parts << join_key if joined
      parts << dotted_key
      safe_join(parts)
    end
  end

  # Through the middle of each bar's slot, so a point sits over the bar it's
  # read against; broken where a day has no data, as a line is. Haloed in
  # white so it shows over a bar of any shade.
  def previous_bars_line(keys, previous, max)
    slot = CHART_WIDTH.to_f / [keys.size, 1].max
    safe_join(line_runs(previous).flat_map do |run|
      # Held at the axis below zero, as there are no bars there to read it against; the readout gives the figure.
      points = run.map do |value, i|
        "#{((i + 0.5) * slot).round(2)},#{(CHART_HEIGHT - [value.to_f, 0].max / max * CHART_HEIGHT).round(2)}"
      end.join(" ")
      [["white", 4, "0 4"], [BAR_COLOR, 2, "0 4"]].map do |stroke, width, dashes|
        tag.polyline(
          id: chart_mark_id("previous", stroke, keys, run),
          points: points,
          fill: "none",
          stroke: stroke,
          "stroke-width": width,
          "stroke-linejoin": "round",
          "stroke-linecap": "round",
          "stroke-dasharray": dashes,
          "vector-effect": "non-scaling-stroke",
          class: "chart-rise pointer-events-none",
          data: {previous: ""}
        )
      end
    end)
  end

  # The first series is filled beneath, so the main figure stands out from
  # the ones it's compared against.
  def line_marks(keys, series, max, unit, per, events = {}, event_name = nil, unsettled: nil, y_title: nil, precision: nil)
    x = ->(index) { point_x(index, keys.size) }
    y = ->(value) { (CHART_HEIGHT - value.to_f / max * CHART_HEIGHT).round(2) }
    lines = series.each_with_index.flat_map do |line, index|
      line_runs(line.values).map do |run|
        tag.polyline(
          id: chart_mark_id(line.name, per, keys, run),
          points: run.map { |value, i| "#{x.(i)},#{y.(value)}" }.join(" "),
          fill: "none",
          stroke: line.color || "currentColor",
          "stroke-width": 2,
          "stroke-linejoin": "round",
          "stroke-dasharray": line.dasharray,
          "stroke-linecap": ("round" if line.dotted),
          "stroke-opacity": (EARLIER_OPACITY if line.against),
          "vector-effect": "non-scaling-stroke",
          class: [(line_class(index) unless line.color), "chart-rise pointer-events-none transition-[opacity,stroke-width]"],
          data: {series: index, series_line: "", figure: line.name}
        )
      end
    end
    # Faint and dashed, so a stretch only joined up doesn't read as measured;
    # a dotted line keeps its dots so it's still told apart.
    joins = series.each_with_index.flat_map do |line, index|
      gap_joins(line.values).map do |points|
        tag.polyline(
          id: chart_mark_id(line.name, "join", per, keys, points),
          points: points.map { |value, i| "#{x.(i)},#{y.(value)}" }.join(" "),
          fill: "none",
          stroke: line.color || "currentColor",
          "stroke-width": 2,
          "stroke-dasharray": line.dotted ? "0 4" : "4 3",
          "stroke-linecap": ("round" if line.dotted),
          "stroke-opacity": UNSHOWN_OPACITY,
          "vector-effect": "non-scaling-stroke",
          class: [(line_class(index) unless line.color), "chart-rise pointer-events-none transition-opacity"],
          data: {series: index, figure: line.name}
        )
      end
    end
    # Each chart's own, since one inside a hidden tab paints nothing for the
    # charts that borrow it.
    fade_id = unique_dom_id("area-fade")
    # Broken where the line is, so a day without data isn't shaded as none.
    areas = line_runs(series.first.values).map do |run|
      tag.polygon(
        id: chart_mark_id(series.first.name, "area", per, keys, run),
        points: "#{x.(run.first.last)},#{CHART_HEIGHT} #{run.map { |value, i| "#{x.(i)},#{y.(value)}" }.join(" ")} #{x.(run.last.last)},#{CHART_HEIGHT}",
        fill: "url(##{fade_id})",
        class: "chart-rise transition-opacity",
        data: {
          series: 0,
          figure: series.first.name
        }
      )
    end
    # Fading to nothing at the baseline, so the area reads as a wash under the
    # line rather than a slab.
    fade = tag.defs do
      tag.linearGradient(id: fade_id, x1: 0, x2: 0, y1: 0, y2: 1) do
        safe_join([tag.stop(offset: "0%", "stop-color": "#94a3b8", "stop-opacity": 0.35), tag.stop(offset: "100%", "stop-color": "#94a3b8", "stop-opacity": 0.02)])
      end
    end
    # One readout per day for every series, so no line has to be hit to be
    # read.
    compared = series.any?(&:against)
    # A compared line is named for what it is the earlier period of, so both
    # read as the same figure on different days.
    metric = ->(line) { metric_name(series, line.against || line, y_title) }
    earlier = series.map do |line|
      (line.keys || previous_chart_keys(keys, per)) if line.against
    end
    hits = keys.each_with_index.map do |key, index|
      rows = series.each_with_index.map do |line, line_index|
        value = line.values[index]
        {
          value: value.nil? ? "No data" : "#{precision ? number_with_precision(value, precision: precision, delimiter: ",") : number_with_delimiter(value)}#{unit}",
          **compared_name(metric.(line), (earlier[line_index] || keys)[index], per, compared, (previous_period_name || line.name if line.against)),
          color: line.color || LINE_COLORS.fetch(line_index, LINE_COLORS.last),
          dashed: (true if line.dashed),
          dotted: (true if line.dotted),
          marker: line.marker,
          earlier: (true if line.against),
          y: (y.(value) unless value.nil?)
        }.compact
      end
      series.each_with_index do |line, line_index|
        before = series.find { |other| other.against.equal?(line) }&.values&.at(index)
        next if before.nil? || line.values[index].nil?

        rows[line_index].merge!(change: compare_change(line.values[index], before), tone: line.values[index] <=> before)
      end
      rows += events.fetch(key, []).map do |name|
        {
          name: event_name,
          value: name,
          color: EVENT_COLOR,
          marker: EVENT_MARKER,
          event: true
        }
      end
      tag.rect(
        **point_hit(index, keys.size),
        y: 0,
        height: CHART_HEIGHT,
        fill: "transparent",
        data: chart_tip(time_tip_title(key, per, index, compared), rows, x: x.(index), note: unsettled_note(key, per, unsettled), key: zoom_key(key, per))
      )
    end
    safe_join([fade, *areas, *joins.reverse, *lines.reverse, *hits])
  end

  # Nothing where either period has no data, so no change is made up, nor
  # from a figure below zero, which a percentage change can't be read from.
  def compare_change(current, before)
    unless current.nil? || before.nil? || current.negative? || before.negative?
      CompareChange.label(current, before)
    end
  end

  # So a line's ends are found at a glance and a line of one point still
  # shows. Raised, or an axis on the right would run across the last ones.
  def line_end_markers(keys, series, max, per)
    safe_join(series.each_with_index.flat_map do |line, index|
      known = line.values.each_index.reject { |i| line.values[i].nil? }
      [known.first, known.last].compact.uniq.map do |i|
        position = "left: #{x_percent(i, keys.size, true)}%; top: #{(100 - line.values[i].to_f / max * 100).round(2)}%"
        color = line.color || LINE_COLORS.fetch(index, LINE_COLORS.last)
        id = chart_mark_id(line.name, "end", per, keys, i, line.values[i])
        if line.marker
          tag.span(
            marker_svg(line.marker, color, size: 10, outline: true),
            id: id,
            class: "chart-end pointer-events-none absolute z-1 flex -translate-x-1/2 -translate-y-1/2 transition-opacity",
            style: position,
            data: {
              series: index,
              line_end: "",
              figure: line.name
            },
            aria: {hidden: true}
          )
        else
          tag.span(
            id: id,
            class: "chart-end pointer-events-none absolute z-1 size-2 -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-white transition-opacity",
            style: "#{position}; background-color: #{color}",
            data: {
              series: index,
              line_end: "",
              figure: line.name
            },
            aria: {hidden: true}
          )
        end
      end
    end)
  end

  # On the axis rather than the line, so a mark never hides a point; the
  # day's readout names what happened.
  def event_markers(keys, events, lines: true)
    safe_join(events.keys.map do |key|
      tag.span(
        marker_svg(EVENT_MARKER, EVENT_COLOR, size: 10, outline: true),
        class: "pointer-events-none absolute bottom-0.5 flex -translate-x-1/2",
        style: "left: #{x_percent(keys.index(key), keys.size, lines)}%",
        data: {event: ""},
        aria: {hidden: true}
      )
    end)
  end

  # Outlined in white on a line, so it stands clear of the lines it sits on.
  def marker_svg(marker, color, size:, outline: false, opacity: nil)
    tag.svg(width: size, height: size, viewBox: "-1 -1 12 12", class: "shrink-0 overflow-visible", style: ("opacity: #{opacity}" if opacity), aria: {hidden: true}) do
      tag.path(d: MARKERS.fetch(marker), fill: color, stroke: ("#fff" if outline), "stroke-width": (2 if outline), "paint-order": ("stroke" if outline))
    end
  end

  def line_class(index)
    index.zero? ? "text-slate-800" : "text-slate-400"
  end

  def chart_key_label(key)
    key.respond_to?(:strftime) ? l(key, format: "%a, %-d %b %Y") : key.to_s
  end

  def chart_bucket_label(key, per)
    return chart_key_label(key) unless key.respond_to?(:strftime)

    if per == :hour
      key.strftime("%a, %-d %b %Y, %H:00 %Z")
    else
      bucket_span(key, per) || chart_key_label(key)
    end
  end

  # Both ends, so a week's, month's or year's readout doesn't look like a
  # single day's. The year is given once when both ends share it.
  def bucket_span(start, per)
    last, format = case per
    when :week then [start + 6.days, "%-d %b"]
    when :month then [start.next_month, "%b"]
    when :year then return "#{start.year} – #{start.year + 1}"
    else return
    end
    dated = "#{format}, %Y"
    "#{l(start, format: start.year == last.year ? format : dated)} – #{l(last, format: dated)}"
  end

  # The year once when both ends share it, and no commas, so a range fits on
  # a line.
  def compact_period(text)
    range = text.to_s.sub(/\A(\d+ \w{3}), (\d{4}) – (\d+ \w{3}), (\d{4})\z/) do
      $2 == $4 ? "#{$1} – #{$3}, #{$4}" : $&
    end
    range.gsub(/, (\d{4})/, ' \1')
  end

  def chart_point_label(key, per)
    if per == :day && key.respond_to?(:strftime)
      key.strftime("%a, %-d %b, %Y")
    else
      chart_bucket_label(key, per)
    end
  end

  # An hour is dated by its day as well, which a count of hours can't say.
  def positional?(per)
    %i[day week month year].include?(per)
  end

  # A readout is headed by its place in the period, with the date beside the
  # figures, since an earlier period beside it has different dates.
  def time_tip_title(key, per, index, compared)
    return chart_bucket_label(key, per) unless key.respond_to?(:strftime)

    if compared || positional?(per)
      "#{per.to_s.capitalize} #{index + 1}"
    else
      chart_point_label(key, per)
    end
  end

  # A figure beside an earlier period is read against it, so it needs the day
  # it is for; where the buckets aren't dates, the period's own name does that.
  def compared_name(metric, key, per, compared, period_name = nil)
    unless compared || (key.respond_to?(:strftime) && positional?(per))
      return {name: metric}
    end

    period_name ||= current_period_name
    date = if key.respond_to?(:strftime)
      chart_bucket_label(key, per)
    else
      (compact_period(period_name) if period_name)
    end
    {name: metric, period: date}.compact
  end

  def previous_period_name
    @period.previous.to_s if @period.respond_to?(:compare?) && @period.compare?
  end

  # So the figure for this period says which it is, as the earlier one does.
  def current_period_name
    @period.to_s if @period.respond_to?(:compare?) && @period.compare?
  end

  # A lone figure is already named by the axis; among several each needs its
  # own name, and an earlier period's line takes its counterpart's so both
  # read as one figure.
  def metric_name(series, line, y_title)
    line.metric ||
      (series.count { |other| other.against.nil? } == 1 ? y_title : (line.against || line).name)
  end

  # So each of the compared period's figures can be dated.
  def previous_chart_keys(keys, per)
    unless @period.respond_to?(:previous) &&
      @period.compare? &&
      keys.first.respond_to?(:strftime)
      return
    end

    bucket = lambda do |date|
      case per
      when :week then date.beginning_of_week(keys.first.wday.zero? ? :sunday : :monday)
      when :month then date.beginning_of_month
      when :year then date.beginning_of_year
      when :day then date
      end
    end
    first = bucket.(@period.previous.from)
    return unless first

    # A chart started on its first figure rather than the period's first
    # day is set against the days as far into the period compared with.
    start = bucket.(@period.from)
    skipped = [buckets_between(start, keys.first.to_date, per), 0].max
    (skipped...skipped + keys.size).map do |index|
      case per
      when :week then first + (7 * index)
      when :month then first >> index
      when :year then first >> (12 * index)
      else first + index
      end
    end
  end

  def buckets_between(from, to, per)
    case per
    when :week then ((to - from) / 7).to_i
    when :month then (to.year * 12 + to.month) - (from.year * 12 + from.month)
    when :year then to.year - from.year
    else (to - from).to_i
    end
  end

  # The buckets before a chart's first figure, in this period or the one
  # compared with, would only draw as a flat line or no bars, so a chart over
  # dates starts where its data does, on that day, week or month. One with no
  # figures at all is left whole. Hours stay, as a window that short is read
  # whole.
  def leading_empty(keys, values)
    return 0 unless keys.first.instance_of?(Date)

    keys.each_index.find do |index|
      values.any? { |list| !list[index].nil? && list[index] != 0 }
    end.to_i
  end

  # Copies, so a caller's series are left as they were, with each compared
  # line still pointing at the copy of the line it's compared with.
  def trimmed_series(series, skip)
    return series unless skip.positive?

    copies = {}.compare_by_identity
    series.each do |line|
      copies[line] = line.dup.tap do |copy|
        copy.values, copy.keys = line.values.drop(skip), line.keys&.drop(skip)
      end
    end
    copies.each_value do |copy|
      copy.against = copies.fetch(copy.against, copy.against) if copy.against
    end
    copies.values
  end

  def compared_readings(metric, current, before, previous_name, color: nil, current_value: nil, before_value: nil)
    now = current_period_name
    [{
      name: metric,
      period: (compact_period(now) if now),
      value: current,
      color: color,
      change: compare_change(current_value, before_value),
      tone: (current_value <=> before_value if current_value && before_value)
    }.compact,
     {
       name: metric,
       period: compact_period(previous_name),
       value: before,
       color: color,
       dotted: true,
       earlier: true
     }.compact]
  end

  # A week or month counts as unsettled once any of its days is, so a total
  # still being added to doesn't read as final; an hour by the day it's in.
  def unsettled_note(key, per, unsettled)
    return unless unsettled && key.respond_to?(:to_date)

    last = case per
    when :week then key.to_date + 6
    when :month then key.to_date.end_of_month
    when :year then key.to_date.end_of_year
    else key.to_date
    end
    UNSETTLED_NOTE if last >= unsettled
  end
end
