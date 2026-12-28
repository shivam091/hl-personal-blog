# encoding: UTF-8

module ReportTablesHelper
  REPORT_TABLE_CLASS = "w-full border-collapse text-sm"
  REPORT_HEADING_CLASS = "px-3 py-1.5 font-medium whitespace-nowrap"
  REPORT_CELL_CLASS = "px-3 py-1.5 text-right tabular-nums"
  EXPORT_LINK_CLASS = "inline-flex items-center gap-1 text-xs font-medium text-slate-600 hover:text-slate-900 hover:underline"
  FILTER_SELECT_CLASS = "h-8 rounded-md border border-slate-300 bg-white px-2.5 py-0 text-sm font-normal text-slate-900 shadow-sm focus:border-slate-500 focus:ring-1 focus:ring-slate-500 focus:outline-none"
  TABLE_ROW_CLASS = "border-t border-slate-200"
  TITLE_CELL_CLASS = "w-full px-3 py-1.5"
  NAME_CELL_CLASS = "px-3 py-1.5 font-medium"
  MUTED_CELL_CLASS = "px-3 py-2 whitespace-nowrap text-slate-500"
  MUTED_NUMBER_CELL_CLASS = "px-3 py-2 text-right tabular-nums text-slate-500"
  DATE_CELL_CLASS = "px-3 py-1.5 text-right whitespace-nowrap text-slate-500"
  # For a figure with its change stacked under it, so the two stay one block wide.
  NOWRAP_CELL_CLASS = "#{REPORT_CELL_CLASS} whitespace-nowrap"
  LIST_HEADING_CLASS = "px-3 py-2.5 font-semibold"
  LIST_HEADING_RIGHT_CLASS = "px-3 py-2.5 text-right font-semibold"

  def table_class = REPORT_TABLE_CLASS

  def th_class = REPORT_HEADING_CLASS

  def cell_class = REPORT_CELL_CLASS

  def export_class = EXPORT_LINK_CLASS

  def select_class = FILTER_SELECT_CLASS

  def table_row_class = TABLE_ROW_CLASS

  def title_cell_class = TITLE_CELL_CLASS

  def name_cell_class = NAME_CELL_CLASS

  def muted_cell_class = MUTED_CELL_CLASS

  def muted_number_cell_class = MUTED_NUMBER_CELL_CLASS

  def date_cell_class = DATE_CELL_CLASS

  def nowrap_cell_class = NOWRAP_CELL_CLASS

  def list_heading_class = LIST_HEADING_CLASS

  def list_heading_right_class = LIST_HEADING_RIGHT_CLASS

  # A total goes in the head, under the column names, as on the list pages, so each row is read against it.
  # Takes the layout, so a report's table follows the density and sticky head chosen for its list.
  # A row with a detail panel brings its own tbody, keeping the two together.
  # Positioned, so screen-reader text and tooltips in the table scroll with it
  # rather than stretching the card around it to the table's full width.
  def report_table(heads, total: nil, head_class: "text-slate-500", layout: nil, bodies: false, &rows)
    sticky = layout&.sticky_header?
    tag.div(class: ["relative overflow-x-auto", (ListLayoutsHelper::STICKY_SCROLL_CLASS if sticky)]) do
      tag.table(class: [table_class, (ListLayoutsHelper::COMPACT_CLASS if layout&.compact?)]) do
        safe_join([tag.thead(class: [head_class, (ListLayoutsHelper::STICKY_HEAD_CLASS if sticky)]) { safe_join([tag.tr { safe_join(heads) }, total].compact) },
          bodies ? capture(&rows) : tag.tbody { capture(&rows) }])
      end
    end
  end

  # Anything beside the link goes at the other end of the same line, so a card ends in one footer, not two.
  def csv_footer(url, label = "CSV", beside: nil, follow: nil)
    tag.p(class: beside ? card_footer_class.sub("justify-end", "items-center justify-between gap-2") : card_footer_class) do
      safe_join([beside, link_to(url, class: export_class, data: {in_place_follow: follow}) { safe_join([icon("download", size: 12), label], "\n") }].compact)
    end
  end

  # A chevron rather than the download icon, so leading on to a fuller page reads apart from an export.
  def more_link(label, url)
    link_to(url, class: export_class) { safe_join([label, icon("chevron-right", size: 12)], "\n") }
  end

  def more_footer(label, url)
    tag.p(more_link(label, url), class: card_footer_class)
  end

  def report_th(content = nil, align = :left, **attributes, &block)
    tag.th(content, scope: "col", class: [th_class, "text-#{align}"], **attributes, &block)
  end
end
