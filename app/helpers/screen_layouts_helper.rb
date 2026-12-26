# encoding: UTF-8

# Apart from ListLayoutsHelper, as a screen without rows needs these too.
module ScreenLayoutsHelper
  SORT_BY_TAB = "Each tab's own"

  def columns_button(layout)
    link_to edit_screen_layout_path(layout.key), data: {turbo_frame: "modal"},
      title: "Choose, order and sort this list's columns",
      class: ViewClassesHelper::OUTLINE_BUTTON_CLASS do
      safe_join([icon("columns", size: 14), "Columns"])
    end
  end

  def sort_summary(layout)
    return SORT_BY_TAB if layout.sorted_by_tab?

    key, direction = layout.default_sort
    column = layout.sortable_columns.find { |candidate| candidate.key == key }
    return "Unsorted" unless column

    "#{column.label}, #{direction == "asc" ? "ascending" : "descending"}"
  end

  def layout_period_summary(layout)
    summary = [
      Period.preset_label(layout.default_period),
      Period::COMPARES.fetch(layout.default_compare).downcase_first
    ]
    if layout.default_exclude
      summary << "excluding #{Period::EXCLUDES.fetch(layout.default_exclude).downcase_first}"
    end
    summary.join(", ")
  end

  def layout_tab_label(layout)
    if layout.default_tab
      layout.tabs.choices.fetch(layout.default_tab).first
    else
      layout.tabs.all_label
    end
  end

  def layout_display_summary(layout)
    summary = [layout.density.capitalize]
    summary << "row numbers" if layout.row_numbers?
    summary << "fixed header" if layout.sticky_header?
    summary.join(", ")
  end

  def layout_sort_options(layout)
    [
      *([[SORT_BY_TAB, ""]] if layout.tabbed?),
      *layout.sortable_columns.map { |column| [column.label, column.key] }
    ]
  end

  # The picker's own choices, so a screen opens on any of them; a custom
  # range or country needs dates or a country of its own.
  def layout_period_options
    ScreenLayout::PERIODS.map do |key, preset|
      [Period.preset_label(preset), key]
    end
  end

  def layout_compare_options
    ScreenLayout::COMPARES.map { |key| [Period::COMPARES.fetch(key), key] }
  end

  def layout_exclude_options
    [["Nothing", ""], *Period::EXCLUDES.map { |key, label| [label, key] }]
  end

  def layout_tab_options(layout)
    layout.tabs.options.map { |label, key| [label, key.to_s] }
  end

  def cards_button(layout)
    link_to edit_screen_layout_path(layout.key), data: {turbo_frame: "modal"},
      title: "Choose and order the dashboard's cards, and what they open on",
      class: ViewClassesHelper::OUTLINE_BUTTON_CLASS do
      safe_join([icon("layout-dashboard", size: 14), "Cards"])
    end
  end

  # "Columns" would misname the dashboard's cards, in a dialog the two share.
  def layout_item_name(layout)
    layout.is_a?(DashboardLayout) ? "card" : "column"
  end

  def layout_granularity_options
    DashboardLayout::GRANULARITIES.map { |bucket| [bucket.capitalize, bucket] }
  end

  def layout_granularity_summary(layout)
    if layout.granularity == "automatic"
      "By the period's length"
    else
      "By #{layout.granularity}"
    end
  end
end
