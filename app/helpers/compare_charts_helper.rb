# encoding: UTF-8

module CompareChartsHelper
  # The earlier period is a dotted line in either style, so bars stay bars
  # whether or not there's anything to compare.
  def compared_time_chart(points, previous:, previous_name:, label:, y_title:, style: :bars, **options)
    unless previous
      return time_chart(
        points,
        label: label,
        y_title: y_title,
        style: style,
        **options
      )
    end

    label = "#{label}, against #{previous_name}"
    earlier = aligned(previous, points.size)
    if style == :bars
      return time_chart(
        points,
        label: label,
        y_title: y_title,
        legend: y_title,
        previous: earlier,
        previous_name: previous_name,
        **options
      )
    end

    current = ChartsHelper::Series.new(
      name: y_title,
      values: points.map(&:last)
    )
    line_chart(
      points.map(&:first),
      [
        current,
        ChartsHelper::Series.new(
          name: "#{y_title}, #{previous_name}",
          values: earlier,
          dotted: true,
          color: ChartsHelper::LINE_COLORS.first,
          against: current
        )
      ],
      label: label,
      y_title: y_title,
      **options
    )
  end

  # The chart's own key gives each slice's count and share; what an earlier
  # period adds is how each moved, which an arc can't show.
  def donut_comparison(counts, previous, unit:, previous_name:)
    rows = counts.map { |key, count| [key.to_s, count.to_i] }.reject do |_, count|
      count.zero?
    end.sort_by { |key, count| [-count, key] }
    return if rows.empty?

    shown = if rows.size > ChartsHelper::DONUT_SLICES
      rows.first(ChartsHelper::DONUT_SLICES - 1)
    else
      rows
    end
    rest = rows.drop(shown.size)
    slices = shown + (rest.any? ? [["Other", rest.sum(&:last)]] : [])
    before = previous.transform_keys(&:to_s)
    before_total = before.values.sum.to_f
    other_before = before.reject do |key, _|
      shown.any? { |name, _| name == key }
    end.values.sum
    tag.div(class: "mt-3 border-t border-slate-100 pt-2 text-xs") do
      safe_join([
        tag.p("Against #{previous_name}", class: "mb-1 font-medium text-slate-500"),
        tag.ul(class: "space-y-1") do
          safe_join(slices.map do |name, count|
            earlier = if name == "Other" && rest.any?
              other_before
            else
              before.fetch(name, 0)
            end
            share = if before_total.positive?
              number_to_percentage(earlier / before_total * 100, precision: 1)
            else
              "—"
            end
            tag.li(class: "flex items-center justify-between gap-3") do
              safe_join([
                tag.span(name, class: "min-w-0 truncate text-slate-700"),
                tag.span(class: "whitespace-nowrap tabular-nums text-slate-500") do
                  safe_join(["#{number_with_delimiter(earlier)} #{unit.pluralize(earlier)} · #{share}", row_change(count, earlier, CompareHelper::MORE_IS_BETTER)], " ")
                end
              ])
            end
          end)
        end
      ])
    end
  end

  # A cell's figure beside the one for the period compared with, so a cell is
  # read against itself.
  def cell_readings(metric, current, previous, previous_name)
    unless previous
      return [{value: number_with_delimiter(current), name: metric}]
    end

    compared_readings(metric, number_with_delimiter(current), number_with_delimiter(previous), previous_name, current_value: current, before_value: previous)
  end
end
