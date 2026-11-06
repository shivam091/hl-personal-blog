# encoding: UTF-8

module CountryReportsHelper
  # On the table rather than each cell, as thousands of empty cells repeating
  # their classes would be most of the page.
  PAGES_TABLE_CLASS = "border-separate border-spacing-0 #{ChartsHelper::HEAT_TABLE_CLASS} " \
    "[&_td]:min-w-12 [&_td]:p-0.5 [&_td]:text-center [&_td]:tabular-nums [&_td]:text-slate-300"
  # Opaque, or the cells would show through as they scroll beneath. The
  # shadows reach past the scroller's edges, since rounding at some zoom
  # levels leaves a gap there that the cells show through too.
  PAGES_CORNER_CLASS = "sticky top-0 left-0 z-20 border-b border-slate-200 bg-slate-50 " \
    "px-3 py-1.5 text-left font-medium " \
    "shadow-[-8px_0_var(--color-slate-50),0_-8px_var(--color-slate-50),-8px_-8px_var(--color-slate-50)]"
  PAGES_HEADING_CLASS = "sticky top-0 z-10 border-b border-slate-200 bg-slate-50 " \
    "px-1 py-1.5 text-center font-medium whitespace-nowrap shadow-[0_-8px_var(--color-slate-50)]"
  PAGES_NAME_CLASS = "sticky left-0 z-10 w-40 min-w-40 max-w-40 bg-white px-3 py-0.5 text-left " \
    "font-medium shadow-[-8px_0_var(--color-white)] sm:w-96 sm:min-w-96 sm:max-w-96"

  def page_country_cells(table, page)
    safe_join(table.countries.map do |code|
      cell = table[page, code]
      next tag.td("0") unless cell

      tip = chart_tip("#{page} · #{country_label(code)}", page_country_readings(cell))
      tag.td(heat_cell(number_with_delimiter(cell.views), cell.views, table.max, tip: tip,
        class: "scroll-mt-10 scroll-ml-44 sm:scroll-ml-100"))
    end)
  end

  def page_country_readings(cell)
    others = {
      "Likes" => cell.likes,
      "Sign-ups" => cell.signups,
      "Mixpanel views" => cell.mixpanel_views,
      "Search clicks" => cell.clicks,
      "Search impressions" => cell.impressions
    }.compact.map { |name, count| {value: number_with_delimiter(count), name: name} }
    if cell.position
      position = number_with_precision(cell.position, precision: 1)
      others << {value: position, name: "Search position"}
    end

    cell_readings("Views", cell.views, cell.views_before, @period.previous.to_s) + others
  end
end
