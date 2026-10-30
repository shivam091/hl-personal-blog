# encoding: UTF-8

module ListLayoutsHelper
  # A fixed header needs the list to scroll inside its own box, since
  # sticky stops at the nearest scrolling ancestor.
  STICKY_SCROLL_CLASS = "max-h-[75vh] overflow-y-auto"
  # Set on the table rather than each cell, so every list gets the density
  # without its cells knowing about it.
  COMPACT_CLASS = "[&_td]:py-1 [&_th]:py-1.5"
  STICKY_HEAD_CLASS = "sticky top-0 z-10 shadow-[0_1px_0_var(--color-slate-200)]"

  def list_container_class(layout)
    [ViewClassesHelper::TABLE_CARD_CLASS, (STICKY_SCROLL_CLASS if layout&.sticky_header?)]
  end

  def list_table_class(layout)
    ["w-full border-collapse text-left text-sm", (COMPACT_CLASS if layout&.compact?)]
  end

  def list_head_class(layout)
    [ViewClassesHelper::TABLE_HEAD_CLASS, (STICKY_HEAD_CLASS if layout&.sticky_header?)]
  end

  # Shared, so every list takes its density and sticky head the same way. A
  # row with a detail panel brings its own tbody, keeping the two together.
  def list_table(layout, heads:, total: nil, bodies: false, **options, &rows)
    tag.div(class: list_container_class(layout), **options) do
      tag.table(class: list_table_class(layout)) do
        body = capture(&rows)
        safe_join([tag.thead(class: list_head_class(layout)) { safe_join([tag.tr(heads), total.presence].compact) }, bodies ? body : tag.tbody(body)])
      end
    end
  end

  # A list's checkbox or expand column leads, as it acts on the row and
  # isn't one of the columns a layout moves or hides.
  def layout_heads(layout, sorting, keep:, leading: nil, labels: {}, titles: {}, extras: {})
    safe_join([leading, row_number_heading(layout), *layout.visible_columns.map do |column|
      layout_header(column, sorting, keep: keep, label: labels[column.key], title: titles[column.key], extra: extras[column.key])
    end].compact)
  end

  # A heading only links to a sort the list allows, so no link leads to an order it ignores.
  def layout_header(column, sorting, keep:, label: nil, title: nil, extra: nil)
    classes = [column.align == "right" ? list_heading_right_class : list_heading_class, extra]
    if column.sortable?
      sort_header(sorting, label || column.label, column.key, keep: keep, class: classes, title: title)
    else
      tag.th(label || column.label, scope: "col", class: classes, title: title)
    end
  end

  # Named for screen readers, as the column it heads has no text of its own.
  def expand_heading
    tag.th(tag.span("Expand", class: "sr-only"), scope: "col", class: "w-10 px-3 py-2.5")
  end

  def expand_button(controls, label)
    tag.button(type: "button",
      class: "group inline-flex rounded p-1 text-slate-500 hover:bg-slate-100 hover:text-slate-900 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-slate-400",
      aria: {expanded: "false", controls: controls, label: label}, data: {action: "disclosure#toggle", disclosure_target: "button"}) do
      icon("chevron-down", class: "transition-transform duration-150 group-aria-expanded:rotate-180")
    end
  end

  # A list without a layout numbers its rows, as every list did before layouts.
  def row_numbers?(layout)
    layout.nil? || layout.row_numbers?
  end

  def row_number_heading(layout)
    tag.th("#", scope: "col", class: list_heading_right_class, aria: {label: "Row number"}) if row_numbers?(layout)
  end

  def layout_row_number(layout, number)
    tag.td(number_with_delimiter(number), class: muted_number_cell_class) if row_numbers?(layout)
  end

  # So a Total row's cells stay under their columns when rows are numbered.
  def row_number_blank(layout)
    tag.td if row_numbers?(layout)
  end

  # Built from the layout, so each total stays under its column wherever
  # that's moved, and leaves with it when hidden.
  def layout_total_row(layout, leading: 0, &cell)
    blanks = Array.new(leading) { tag.td } + [row_number_blank(layout)].compact
    tag.tr(class: "bg-white text-slate-900") do
      safe_join([*blanks, *layout.visible_columns.map { |column| capture(column.key, &cell).presence || tag.td }])
    end
  end

  # So a row's detail panel spans the table however many columns show.
  def layout_colspan(layout, leading: 0)
    layout.visible_columns.size + (row_numbers?(layout) ? 1 : 0) + leading
  end

  def columns_button(layout)
    link_to edit_list_layout_path(layout.key), data: {turbo_frame: "modal"},
      title: "Choose, order and sort this list's columns",
      class: ViewClassesHelper::OUTLINE_BUTTON_CLASS do
      safe_join([icon("columns", size: 14), "Columns"])
    end
  end

  def sort_summary(layout)
    key, direction = layout.default_sort
    column = layout.sortable_columns.find { |candidate| candidate.key == key }
    return "Unsorted" unless column

    "#{column.label}, #{direction == "asc" ? "ascending" : "descending"}"
  end

  def layout_period_summary(layout)
    [Period.preset_label(layout.default_period), Period::COMPARES.fetch(layout.default_compare).downcase_first,
     ("excluding #{Period::EXCLUDES.fetch(layout.default_exclude).downcase_first}" if layout.default_exclude)].compact.join(", ")
  end

  def layout_tab_label(layout)
    layout.default_tab ? layout.tabs.choices.fetch(layout.default_tab).first : layout.tabs.all_label
  end

  def layout_display_summary(layout)
    [layout.density.capitalize, ("row numbers" if layout.row_numbers?), ("fixed header" if layout.sticky_header?)].compact.join(", ")
  end

  def layout_sort_options(layout)
    layout.sortable_columns.map { |column| [column.label, column.key] }
  end

  # The picker's own choices, so the list opens on any of them; a custom
  # range or country needs dates or a country of its own.
  def layout_period_options
    ListLayout::PERIODS.map { |key, preset| [Period.preset_label(preset), key] }
  end

  def layout_compare_options
    ListLayout::COMPARES.map { |key| [Period::COMPARES.fetch(key), key] }
  end

  def layout_exclude_options
    [["Nothing", ""], *Period::EXCLUDES.map { |key, label| [label, key] }]
  end

  def layout_tab_options(layout)
    layout.tabs.options.map { |label, key| [label, key.to_s] }
  end
end
