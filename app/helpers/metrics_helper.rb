# encoding: UTF-8

module MetricsHelper
  def metric_value(value, format)
    case format
    when :count then number_with_delimiter(value.to_i)
    when :percent then value ? number_to_percentage(value.to_f * 100, precision: 1) : "—"
    when :rate then value ? number_to_percentage(value.to_f * 100, precision: 2, strip_insignificant_zeros: true) : "—"
    when :position then value ? number_with_precision(value, precision: 1) : "—"
    when :score, :ratio then value ? number_with_precision(value, precision: 2) : "—"
    when :duration then value ? engagement_duration(value) : "—"
    when :milliseconds then value ? "#{number_with_delimiter(value.round)} ms" : "—"
    end
  end

  def short_metric_value(value, format)
    (format == :count) ? short_count(value.to_i) : metric_value(value, format)
  end

  # A control laid over a shortened figure keeps the figure's own title from
  # ever showing.
  def exact_title(value, format)
    if format == :count && value.to_i >= ChartsHelper::SHORT_FROM
      number_with_delimiter(value.to_i)
    end
  end

  # Shorter than a figure in full, since an axis label has a narrow column.
  def axis_value(value, format)
    case format
    when :count then compact_number(value)
    when :percent, :rate then number_to_percentage(value * 100, precision: 2, strip_insignificant_zeros: true)
    else number_with_precision(value, precision: 1, strip_insignificant_zeros: true)
    end
  end

  def share_of_total(value, total)
    return if total.to_f.zero?

    number_to_percentage(value.to_f / total * 100, precision: 2, strip_insignificant_zeros: true)
  end

  def engagement_duration(seconds)
    seconds = seconds.to_f.round
    if seconds >= 60
      "#{seconds / 60}m #{format("%02d", seconds % 60)}s"
    else
      "#{seconds}s"
    end
  end

  # Changes only show once a comparison is picked, so
  # every badge on a page answers the same question.
  def comparing?
    @period&.compare?
  end

  # Stacked under the figure so a column's figures stay aligned. Forced for a
  # table that exists to show change, so it isn't left with only the figures
  # when comparison is switched off.
  def row_change(current, previous, metric, stacked: true, force: false)
    return unless force || comparing?

    label = CompareChange.label(current, previous)
    block = "block basis-full " if stacked
    before = if @period&.compare_countries?
      country_label(@period.compare_country)
    else
      "the period before"
    end
    case label
    when CompareChange::NONE_IN_EITHER then return tag.span(
      label,
      class: "#{block}text-xs text-slate-500",
      title: "None in either period"
    )
    when CompareChange::NEW then return tag.span(
      label,
      class: "#{block}text-xs text-emerald-700",
      title: "None in #{before}"
    )
    when CompareChange::UNCHANGED then return tag.span(
      label,
      class: "#{block}text-xs text-slate-500",
      title: "No change from #{before}"
    )
    end

    current = current.to_f
    previous = previous.to_f
    change = current - previous
    better = metric.lower_is_better ? change.negative? : change.positive?
    tag.span(
      label,
      class: ["#{block}text-xs", better ? "text-emerald-700" : "text-red-700"],
      title: "#{change.positive? ? "Up" : "Down"} from #{metric.try(:format) ? metric_value(previous, metric.format) : number_with_delimiter(previous.round)} in #{before}"
    )
  end

  # The change is left out without an earlier period holding data, so a first
  # period doesn't read as everything new.
  def count_figure(current, previous, compared:, measure: CompareHelper::MORE_IS_BETTER)
    parts = [number_with_delimiter(current)]
    parts << row_change(current, previous, measure) if compared
    safe_join(parts)
  end

  # Coloured by whether the change is good rather than by its sign, since a
  # lower search position is a better one.
  def metric_change(current, previous, metric, format: nil)
    return unless comparing?

    before = if @period.compare_countries?
      country_label(@period.compare_country)
    else
      "the period before"
    end
    if @period.compare_countries? &&
      (current.nil? || previous.nil? || previous.zero?)
      return tag.span(
        "—",
        class: "text-slate-500",
        title: "Not split by country, or none in #{country_label(@period.compare_country)}"
      )
    end
    if current.nil? || previous.nil? || previous.zero?
      return tag.span("No earlier data", class: "text-slate-500")
    end

    shown = previous_figure(previous, format || metric.try(:format))
    change = (current.to_f - previous) / previous
    if change.abs < 0.0005
      return tag.span(
        "No change",
        class: "text-slate-500",
        title: "Same as #{shown} in #{before}"
      )
    end

    better = metric.lower_is_better ? change.negative? : change.positive?
    tag.span(
      class: ["inline-flex items-center gap-0.5 font-medium tabular-nums", better ? "text-emerald-700" : "text-red-700"],
      title: "#{change.positive? ? "Up" : "Down"} from #{shown} in #{before}"
    ) do
      safe_join([icon(change.positive? ? "arrow-up" : "arrow-down", size: 12), number_to_percentage(change.abs * 100, precision: 1)])
    end
  end

  def previous_figure(value, format)
    return metric_value(value, format) if format

    if value.to_f == value.to_f.round
      number_with_delimiter(value.to_i)
    else
      number_with_precision(value, precision: 2)
    end
  end
end
