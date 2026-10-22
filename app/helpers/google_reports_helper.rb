# encoding: UTF-8

module GoogleReportsHelper
  # Stats from both services mark an unknown country this way, so one check
  # covers both.
  UNKNOWN_COUNTRY = CountryCodes::UNKNOWN

  def metric_value(value, format)
    case format
    when :count then number_with_delimiter(value.to_i)
    when :percent then value ? number_to_percentage(value.to_f * 100, precision: 1) : "—"
    when :rate then value ? number_to_percentage(value.to_f * 100, precision: 2, strip_insignificant_zeros: true) : "—"
    when :position then value ? number_with_precision(value, precision: 1) : "—"
    when :score, :ratio then value ? number_with_precision(value, precision: 2) : "—"
    when :duration then engagement_duration(value)
    when :milliseconds then value ? "#{number_with_delimiter(value.round)} ms" : "—"
    end
  end

  def share_of_total(value, total)
    return if total.to_f.zero?

    number_to_percentage(value.to_f / total * 100, precision: 2, strip_insignificant_zeros: true)
  end

  # Stacked under the figure so a column's figures stay aligned. Forced for a
  # table that exists to show change, so it isn't left with only the figures
  # when comparison is switched off.
  def row_change(current, previous, metric, stacked: true, force: false)
    return unless force || comparing?

    label = CompareChange.label(current, previous)
    block = "block basis-full " if stacked
    before = @period&.compare_countries? ? country_label(@period.compare_country) : "the period before"
    case label
    when CompareChange::NONE_IN_EITHER then return tag.span(label, class: "#{block}text-xs text-slate-400", title: "None in either period")
    when CompareChange::NEW then return tag.span(label, class: "#{block}text-xs text-emerald-700", title: "None in #{before}")
    when CompareChange::UNCHANGED then return tag.span(label, class: "#{block}text-xs text-slate-500", title: "No change from #{before}")
    end

    current = current.to_f
    previous = previous.to_f
    change = current - previous
    better = metric.lower_is_better ? change.negative? : change.positive?
    tag.span(label, class: ["#{block}text-xs", better ? "text-emerald-700" : "text-red-700"],
      title: "#{change.positive? ? "Up" : "Down"} from #{metric.try(:format) ? metric_value(previous, metric.format) : number_with_delimiter(previous.round)} in #{before}")
  end

  def engagement_duration(seconds)
    seconds = seconds.to_f.round
    seconds >= 60 ? "#{seconds / 60}m #{format("%02d", seconds % 60)}s" : "#{seconds}s"
  end

  # Changes only show once a comparison is picked, so
  # every badge on a page answers the same question.
  def comparing?
    @period&.compare?
  end

  # Coloured by whether the change is good rather than by its sign, since a
  # lower search position is a better one.
  def metric_change(current, previous, metric, format: nil)
    return unless comparing?

    before = @period.compare_countries? ? country_label(@period.compare_country) : "the period before"
    if @period.compare_countries? && (current.nil? || previous.nil? || previous.zero?)
      return tag.span("—", class: "text-slate-400", title: "Not split by country, or none in #{country_label(@period.compare_country)}")
    end
    return tag.span("No earlier data", class: "text-slate-400") if current.nil? || previous.nil? || previous.zero?

    shown = previous_figure(previous, format || metric.try(:format))
    change = (current.to_f - previous) / previous
    return tag.span("No change", class: "text-slate-500", title: "Same as #{shown} in #{before}") if change.abs < 0.0005

    better = metric.lower_is_better ? change.negative? : change.positive?
    tag.span(class: ["inline-flex items-center gap-0.5 font-medium tabular-nums", better ? "text-emerald-700" : "text-red-700"],
      title: "#{change.positive? ? "Up" : "Down"} from #{shown} in #{before}") do
      safe_join([icon(change.positive? ? "arrow-up" : "arrow-down", size: 12), number_to_percentage(change.abs * 100, precision: 1)])
    end
  end

  def previous_figure(value, format)
    return metric_value(value, format) if format

    value.to_f == value.to_f.round ? number_with_delimiter(value.to_i) : number_with_precision(value, precision: 2)
  end

  def country_label(code)
    code = CountryCodes.normalise(code)
    return "Unknown" if code == UNKNOWN_COUNTRY

    "#{country_flag(code)} #{code}"
  end

  def country_flag(code)
    code.to_s.upcase.chars.map { |char| (char.ord + 127_397).chr(Encoding::UTF_8) }.join
  end
end
