# encoding: UTF-8

module WebVitalsHelper
  WEB_VITAL_RATING_CLASSES = {
    good: "text-emerald-700",
    needs_improvement: "text-amber-700",
    poor: "font-medium text-red-700"
  }.freeze

  def web_vital_rating_class(rating)
    WEB_VITAL_RATING_CLASSES[rating]
  end

  def web_vital_value(metric, value)
    case metric
    when :lcp_ms
      "#{number_with_precision(value / 1000.0, precision: 1)} s"
    when :inp_ms
      "#{value.round} ms"
    when :cls
      number_with_precision(value, precision: 2)
    end
  end
end
