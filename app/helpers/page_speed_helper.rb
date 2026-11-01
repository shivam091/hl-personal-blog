# encoding: UTF-8

module PageSpeedHelper
  def lighthouse_score_class(score)
    case
    when score.nil?
      "text-slate-400"
    when score >= 0.9
      "text-emerald-700"
    when score >= 0.5
      "text-amber-700"
    else
      "font-medium text-red-700"
    end
  end

  FIELD_CATEGORIES = {
    "FAST" => ["Fast", :good],
    "AVERAGE" => ["Average", :needs_improvement],
    "SLOW" => ["Slow", :poor]
  }.freeze

  def field_category_label(category)
    label, rating = FIELD_CATEGORIES[category]
    return tag.span("—", class: "text-slate-400", title: "Too few Chrome users for Google to say") unless label

    tag.span(label, class: web_vital_rating_class(rating))
  end

  def lab_value(field, value)
    if value.nil?
      "—"
    else
      case field
      when :lab_cls
        number_with_precision(value, precision: 3, strip_insignificant_zeros: true)
      when :lab_tbt_ms
        "#{number_with_delimiter(value.round)} ms"
      else
        "#{number_with_precision(value / 1000.0, precision: 1)} s"
      end
    end
  end

  HISTORY_LABELS = {
    "performance" => "Performance",
    "accessibility" => "Accessibility",
    "best_practices" => "Best practices",
    "seo" => "SEO",
    "lab_lcp_ms" => "LCP",
    "lab_fcp_ms" => "FCP",
    "lab_speed_index_ms" => "Speed Index"
  }.freeze

  # Scaled to the axis's unit, since scores are kept 0 to 1 and times in ms.
  def page_speed_history_series(runs_by_day, fields, scale:)
    fields.each_with_index.map do |field, index|
      ChartsHelper::Series.new(
        name: HISTORY_LABELS.fetch(field),
        color: ChartsHelper::SHARE_COLORS[index],
        values: runs_by_day.values.map { |run| run[field] && (run[field] * scale).round(2) }
      )
    end
  end

  def lighthouse_cell_class(score)
    case
    when score.nil?
      "bg-slate-50 text-slate-400"
    when score >= 0.9
      "bg-emerald-100 text-emerald-800"
    when score >= 0.5
      "bg-amber-100 text-amber-800"
    else
      "bg-red-100 font-medium text-red-800"
    end
  end
end
