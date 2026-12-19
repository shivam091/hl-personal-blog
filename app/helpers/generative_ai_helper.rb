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

  def ai_upload_dates(covered)
    "#{l(covered.begin)} – #{l(covered.end)}"
  end

  def ai_upload_title(covered)
    "Google's total for #{ai_upload_dates(covered)}, from the latest Generative AI upload, whatever period is picked"
  end

  # Without Google's name, as they're only headed on its own cards, which are
  # too narrow for it.
  def ai_heads(ai)
    return [] unless ai&.covered

    ["AI impressions", "AI clicks"].map do |heading|
      report_th(heading, title: ai_upload_title(ai.covered))
    end
  end

  # Dashed while the clicks are unknown, as an export made before Google counted
  # them would otherwise read as no one clicking.
  def ai_clicks_figure(clicks, key)
    if clicks
      number_with_delimiter(clicks.fetch(key, 0))
    else
      tag.span(
        "—",
        class: "text-slate-500",
        title: "The latest upload was exported before Google counted AI clicks"
      )
    end
  end

  def ai_cells(impressions, clicks, key, cell: cell_class)
    safe_join([
      tag.td(number_with_delimiter(impressions.fetch(key, 0)), class: cell),
      tag.td(ai_clicks_figure(clicks, key), class: cell)
    ])
  end

  def ai_page_heads(ai_pages)
    ai_pages.columns.map do |column|
      report_th(column.label, title: column.note)
    end
  end

  # Given an engine, the others' columns are dashed, as the row is that
  # engine's alone.
  def ai_page_cells(ai_pages, paths, engine: nil, cell: cell_class)
    safe_join(ai_pages.columns.map do |column|
      total = column.total(paths) if engine.nil? || engine == column.engine
      tag.td(
        total ? number_with_delimiter(total) : tag.span("—", class: "text-slate-500"),
        class: cell
      )
    end)
  end

  def generative_ai_rate(part, whole)
    part.fdiv(whole) if part && whole.to_i.positive?
  end
end
