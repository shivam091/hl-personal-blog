# encoding: UTF-8

module GenerativeAiHelper
  # Google names a page by its full URL, while the blog's own figures name it
  # by path, so the two line up.
  def generative_ai_page(label)
    label.sub(%r{\Ahttps?://[^/]+}i, "").presence || "/"
  end

  # So a figure in the table matches its tile and chart line, as on Search
  # performance.
  def generative_ai_figure(metric, value)
    tag.span(value, style: "color: #{metric.color}")
  end

  # Dashed rather than 0%, since a share of nothing isn't a share.
  def generative_ai_share(shown, seen)
    if seen.to_i.positive?
      number_to_percentage(shown.to_f * 100 / seen, precision: 1)
    else
      tag.span("—", class: "text-slate-500")
    end
  end

  def generative_ai_rate(part, whole)
    part.fdiv(whole) if part && whole.to_i.positive?
  end
end
