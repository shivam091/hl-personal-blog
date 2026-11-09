# encoding: UTF-8

# Sorting, paging and tabs stay out of ScreenLayout, as only rows can use them.
class ListLayout < ScreenLayout
  DENSITIES = %w[comfortable compact].freeze

  Column = Data.define(:key, :label, :sort, :required) do
    def sortable?
      sort.present?
    end
  end

  alias_method :columns, :items
  alias_method :visible_columns, :visible_items
  alias_method :hidden_columns, :hidden_items

  def initialize(key, definition, setting = nil)
    super
    @default_sort = definition[:sort].to_s
    @tabbed = definition.key?(:columns_from)
    @paged = definition[:paged] != false
    @row_numbers = definition[:row_numbers] != false
    @default_per_page = definition[:per_page].presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) ||
                          Pagination::DEFAULT_PER_PAGE_OPTIONS.first
    @tabs_constant = definition[:tabs]
  end

  def sortable_columns
    @definitions.values.select(&:sortable?)
  end

  def sortable?
    sortable_columns.any?
  end

  # A list short enough to show whole is never paged, so it has no page size to choose.
  def paged?
    @paged
  end

  # A report's tabs hold different figures, days in one and queries in another, so no one sort suits
  # them all unless it's chosen.
  def sorted_by_tab?
    @tabbed && !sortable_column(setting&.sort)
  end

  def tabbed?
    @tabbed
  end

  def default_sort
    return if sorted_by_tab?

    column = sortable_column(setting&.sort) ||
               sortable_column(@default_sort) ||
               sortable_columns.first
    [column&.key, setting&.direction.presence_in(Sorting::DIRECTIONS) || column&.sort]
  end

  def default_per_page
    setting&.per_page.presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) ||
      @default_per_page
  end

  # Named in the file rather than repeated there, so a tab's label and
  # filter stay defined once, beside the list that applies them.
  def tabs
    @tabs_constant&.constantize
  end

  def default_tab
    setting&.tab.presence_in(Array(tabs&.choices&.keys))
  end

  def density
    setting&.density.presence_in(DENSITIES) || DENSITIES.first
  end

  def compact?
    density == "compact"
  end

  # A list whose rows already name themselves, such as one row a day, can
  # leave numbers off until someone turns them on.
  def row_numbers?
    saved = setting&.row_numbers
    saved.nil? ? @row_numbers : saved
  end

  def sticky_header?
    setting&.sticky_header == true
  end

  def sorting(params, tiebreaker: :_id)
    columns = sortable_columns.to_h { |column| [column.key, column.sort] }
    Sorting.new(
      params,
      columns: columns,
      tiebreaker: tiebreaker,
      default: default_sort
    )
  end

  def pagination(scope, params)
    Pagination.new(scope, params, default_per_page: default_per_page)
  end

  def filtering(params, fields: [])
    Filtering.new(params, fields: fields, tabs: tabs, default_tab: default_tab)
  end

  private

  # A report's figures are defined beside its breakdowns, so the file names
  # the report rather than repeating them.
  def item_definitions(definition)
    if definition[:columns_from]
      definition[:columns_from].constantize.layout_columns
    else
      definition.fetch(:columns)
    end
  end

  def build_item(key, column)
    Column.new(
      key: key,
      label: column.fetch(:label),
      sort: column[:sort],
      required: column[:required] == true
    )
  end

  # A column the file no longer lets sort can't be a list's sort, even if
  # the file or a saved setting still names it.
  def sortable_column(key)
    column = @definitions[key.to_s]
    column if column&.sortable?
  end

  def own_choices(choices)
    sort = choices[:sort].to_s.presence_in(sortable_columns.map(&:key))
    {
      sort: sort,
      direction: (choices[:direction].to_s.presence_in(Sorting::DIRECTIONS) if sort),
      per_page: (choices[:per_page].to_i.presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) if paged?),
      tab: choices[:tab].to_s.presence_in(Array(tabs&.choices&.keys)),
      density: choices[:density].to_s.presence_in(DENSITIES) || DENSITIES.first,
      row_numbers: flag(choices[:row_numbers], @row_numbers),
      sticky_header: flag(choices[:sticky_header], false)
    }
  end

  def own_defaults
    column = sortable_column(@default_sort) || sortable_columns.first unless @tabbed
    {
      sort: column&.key,
      direction: column&.sort,
      per_page: (@default_per_page if paged?),
      tab: nil,
      density: DENSITIES.first,
      row_numbers: @row_numbers,
      sticky_header: false
    }
  end

  def flag(value, default)
    cast = ActiveModel::Type::Boolean.new.cast(value)
    cast.nil? ? default : cast
  end
end
