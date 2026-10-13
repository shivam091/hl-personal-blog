# encoding: UTF-8

module ListLayoutsHelper
  # A fixed header needs the list to scroll inside its own box, since
  # sticky stops at the nearest scrolling ancestor.
  def list_container_class(layout)
    [ViewClassesHelper::TABLE_CARD_CLASS, ("max-h-[75vh] overflow-y-auto" if layout&.sticky_header?)]
  end

  # Set on the table rather than each cell, so every list gets the density
  # without its cells knowing about it.
  def list_table_class(layout)
    ["w-full border-collapse text-left text-sm", ("[&_td]:py-1 [&_th]:py-1.5" if layout&.compact?)]
  end

  def list_head_class(layout)
    [ViewClassesHelper::TABLE_HEAD_CLASS, ("sticky top-0 z-10 shadow-[0_1px_0_var(--color-slate-200)]" if layout&.sticky_header?)]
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
end
