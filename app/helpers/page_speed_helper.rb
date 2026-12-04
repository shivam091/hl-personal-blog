# encoding: UTF-8

module PageSpeedHelper
  CATEGORY_LABELS = {
    "performance" => "Performance",
    "accessibility" => "Accessibility",
    "best_practices" => "Best practices",
    "seo" => "SEO"
  }.freeze
  # For a column too narrow for the full name.
  CATEGORY_SHORT_LABELS = {
    "performance" => "Perf.",
    "accessibility" => "A11y",
    "best_practices" => "BP",
    "seo" => "SEO"
  }.freeze
  # Read together in one column, since performance is the one that's watched.
  MINOR_CATEGORIES = %w[accessibility best_practices seo].freeze
  LAB_FIELDS = {
    "lab_lcp_ms" => "LCP",
    "lab_fcp_ms" => "FCP",
    "lab_speed_index_ms" => "Speed Index",
    "lab_tbt_ms" => "TBT",
    "lab_cls" => "CLS"
  }.freeze
  # LCP has a column of its own beside the field figure, so the lab column
  # holds the rest.
  LAB_DETAIL_FIELDS = %w[lab_fcp_ms lab_speed_index_ms lab_tbt_ms lab_cls].freeze
  FIELD_VITALS = {
    "field_lcp_ms" => [:lcp_ms, "LCP"],
    "field_inp_ms" => [:inp_ms, "INP"],
    "field_cls" => [:cls, "CLS"]
  }.freeze
  HISTORY_LABELS = CATEGORY_LABELS.merge(LAB_FIELDS).freeze
  NO_FIELD_DATA = "Too few Chrome users for Google to say"

  FIELD_CATEGORIES = {
    "FAST" => ["Fast", :good],
    "AVERAGE" => ["Average", :needs_improvement],
    "SLOW" => ["Slow", :poor]
  }.freeze

  def lighthouse_score_class(score)
    case
    when score.nil?
      "text-slate-500"
    when score >= 0.9
      "text-emerald-700"
    when score >= 0.5
      "text-amber-700"
    else
      "font-medium text-red-700"
    end
  end

  # Kept 0 to 1, shown out of 100 as PageSpeed Insights shows it.
  def lighthouse_score(score)
    score ? (score * 100).round : "—"
  end

  def minor_lighthouse_scores(result)
    MINOR_CATEGORIES.map { |category| lighthouse_score(result[category]) }.join(" · ")
  end

  def lab_details(result)
    LAB_DETAIL_FIELDS.map { |field| lab_value(field, result[field]) }.join(" · ")
  end

  def field_category_label(category)
    label, rating = FIELD_CATEGORIES[category]
    return no_field_data unless label

    tag.span(label, class: web_vital_rating_class(rating))
  end

  # A page too few Chrome users visited is given the whole site's figure, so
  # that one is marked as the site's.
  def field_vital_cell(result, field)
    metric, = FIELD_VITALS.fetch(field)
    value = result[field]
    site = value && result.field_source == "origin"
    tag.td(
      class: ["px-3 py-2 tabular-nums whitespace-nowrap", web_vital_rating_class(Google::PageSpeed::Result.rating(metric, value))],
      title: ("The whole site's figure: too few Chrome users visited this page" if site)
    ) do
      next no_field_data unless value

      parts = [web_vital_value(metric, value)]
      parts << tag.span("site", class: "text-xs text-slate-500") if site
      safe_join(parts.compact, "\n")
    end
  end

  def lab_value(field, value)
    if value.nil?
      "—"
    else
      case field.to_sym
      when :lab_cls
        number_with_precision(value, precision: 3, strip_insignificant_zeros: true)
      when :lab_tbt_ms
        "#{number_with_delimiter(value.round)} ms"
      else
        "#{number_with_precision(value / 1000.0, precision: 1)} s"
      end
    end
  end

  # Mobile in the warmer colour, as the device more likely to be slow.
  def device_color(strategy)
    if strategy == "mobile"
      ChartsHelper::SHARE_COLORS[1]
    else
      ChartsHelper::SHARE_COLORS[0]
    end
  end

  def device_dumbbell_keys
    [["Mobile", device_color("mobile"), :circle], ["Desktop", device_color("desktop"), :square]]
  end

  # Newest first, each beside the latest earlier run with a score, found in
  # one pass rather than by searching back from every row.
  def runs_with_previous(runs)
    previous = nil
    runs.map do |run|
      pair = [run, previous]
      previous = run if run.performance
      pair
    end.reverse
  end

  # Scaled to the axis's unit, since scores are kept 0 to 1 and times in ms.
  def page_speed_history_series(runs_by_day, fields, scale:)
    fields.each_with_index.map do |field, index|
      ChartsHelper::Series.new(
        name: HISTORY_LABELS.fetch(field),
        color: ChartsHelper::SHARE_COLORS[index],
        values: runs_by_day.values.map do |run|
          run[field] && (run[field] * scale).round(2)
        end
      )
    end
  end

  # Lab and field disagree when the test machine isn't what readers use, so
  # a page under the limit in the lab but over it in the field is slow only
  # for real readers.
  def lcp_lab_field_chart(results, good:)
    seconds = ->(ms) { "#{number_with_precision(ms / 1000.0, precision: 1)} s" }
    tick = ->(value) {
      "#{number_with_precision(value, precision: 2, strip_insignificant_zeros: true)} s"
    }
    x_max = round_top([*results.map { |result| result.lab_lcp_ms / 1000.0 }, good * 1.6].max)
    points = results.map do |result|
      color = device_color(result.strategy)
      ChartsHelper::ScatterPoint.new(
        x: result.lab_lcp_ms / 1000.0,
        y: result.field_lcp_ms / 1000.0,
        color: color,
        tip: chart_tip(
          result.page_path || result.url,
          [{value: seconds.(result.lab_lcp_ms), name: "Lab", color: color},
            {value: seconds.(result.field_lcp_ms), name: "Real readers"},
            {value: result.strategy.capitalize, name: "Device"}]
        )
      )
    end

    scatter_chart(
      points,
      curve: [[0, good], [good, good], [good, 0]],
      x_min: 0,
      x_max: x_max,
      x_ticks: [0, x_max / 4.0, x_max / 2.0, x_max * 3 / 4.0, x_max],
      x_tick: tick,
      y_tick: tick,
      x_title: "Lab LCP",
      y_title: "Real readers' LCP",
      label: "Lab LCP against real readers' LCP for each page, with the good limit boxed",
      key: [["Mobile", device_color("mobile")], ["Desktop", device_color("desktop")]]
    )
  end

  def lighthouse_cell_class(score)
    case
    when score.nil?
      "bg-slate-50 text-slate-500"
    when score >= 0.9
      "bg-emerald-100 text-emerald-800"
    when score >= 0.5
      "bg-amber-100 text-amber-800"
    else
      "bg-red-100 font-medium text-red-800"
    end
  end

  private

  def no_field_data
    tag.span("—", class: "text-slate-500", title: NO_FIELD_DATA)
  end
end
