# encoding: UTF-8

# A list's columns as config/list_layouts.yml defines them, with the admin's
# saved choices laid over them. Saved choices are checked against the file
# on every read, so renaming or dropping a column there can't break a list
# that was customized before.
class ListLayout
  DENSITIES = %w[comfortable compact].freeze
  # The picker's own spans, so a list can open on any it offers.
  PERIODS = [*Period::PRESETS, :all_time].to_h { |preset| [preset.to_s, preset] }.freeze
  # Those needing dates or a country of their own can't be a default.
  COMPARES = (Period::COMPARES.keys - %w[custom country]).freeze

  Column = Data.define(:key, :label, :sort, :required, :align) do
    def sortable?
      sort.present?
    end
  end

  attr_reader :key, :label, :route, :setting

  class << self
    # Read on every request rather than at boot, so editing the file shows up
    # without a restart; it's tiny, so this costs nothing.
    def definitions
      Rails.application.config_for(:list_layouts).stringify_keys
    end

    def keys
      definitions.keys
    end

    def find(key)
      key = key.to_s
      definition = definitions.fetch(key) { raise Mongoid::Errors::DocumentNotFound.new(ListSetting, list: key) }
      new(key, definition, ListSetting.where(list: key).first)
    end

    # One query for every list's setting, rather than one per list.
    def all
      settings = ListSetting.where(:list.in => keys).index_by(&:list)
      definitions.map { |key, definition| new(key, definition, settings[key]) }
    end
  end

  def initialize(key, definition, setting = nil)
    @key = key
    @label = definition.fetch(:label)
    @route = definition.fetch(:route)
    @default_sort = definition[:sort].to_s
    @paged = definition[:paged] != false
    @over_period = definition[:period] == true
    @row_numbers = definition[:row_numbers] != false
    @default_per_page = definition[:per_page].presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) || Pagination::DEFAULT_PER_PAGE_OPTIONS.first
    @tabs_constant = definition[:tabs]
    @definitions = columns_definition(definition).to_h do |column_key, column|
      column_key = column_key.to_s
      [column_key, Column.new(key: column_key, label: column.fetch(:label), sort: column[:sort], required: column[:required] == true, align: column[:align])]
    end
    @setting = setting
  end

  def customized?
    setting.present?
  end

  # Columns added to the file since the setting was saved go last, shown,
  # so a new column is noticed rather than silently missing.
  def columns
    saved = Array(setting&.order).filter_map { |column_key| @definitions[column_key] }
    saved | @definitions.values
  end

  def visible_columns
    columns.reject { |column| hidden?(column) }
  end

  def visible_keys
    visible_columns.map(&:key)
  end

  def hidden_columns
    columns.select { |column| hidden?(column) }
  end

  def hidden?(column)
    !column.required && Array(setting&.hidden).include?(column.key)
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

  def default_sort
    column = sortable_column(setting&.sort) || sortable_column(@default_sort) || sortable_columns.first
    [column&.key, setting&.direction.presence_in(Sorting::DIRECTIONS) || column&.sort]
  end

  def default_per_page
    setting&.per_page.presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) || @default_per_page
  end

  # Named in the file rather than repeated there, so a tab's label and
  # filter stay defined once, beside the list that applies them.
  def tabs
    @tabs_constant&.constantize
  end

  def default_tab
    setting&.tab.presence_in(Array(tabs&.choices&.keys))
  end

  # A list over a period can open on a span of its own, as some are read by the week and others by the year.
  def period?
    @over_period
  end

  def default_period
    PERIODS.fetch(setting&.period.to_s) { Period::DEFAULT_DAYS }
  end

  def default_compare
    setting&.compare.presence_in(COMPARES) || Period::DEFAULT_COMPARE
  end

  def default_exclude
    setting&.exclude.presence_in(Period::EXCLUDES.keys)
  end

  def period(params, **options)
    Period.new(params, default_preset: default_period, default_compare: default_compare, default_exclude: default_exclude, **options)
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
    Sorting.new(params, columns: columns, tiebreaker: tiebreaker, default: default_sort)
  end

  def pagination(scope, params)
    Pagination.new(scope, params, default_per_page: default_per_page)
  end

  def filtering(params, fields: [])
    Filtering.new(params, fields: fields, tabs: tabs, default_tab: default_tab)
  end

  # Only known columns, sorts, tabs and page sizes are kept, since the form
  # posts whatever the browser sends. A choice that matches the file's own
  # defaults is dropped rather than stored, so the list keeps following the
  # file and shows as not customized.
  def save(choices)
    order = (Array(choices[:shown]) + Array(choices[:hidden])).map(&:to_s) & @definitions.keys
    order |= @definitions.keys
    hidden = (Array(choices[:hidden]).map(&:to_s) & order).reject { |column_key| @definitions[column_key].required }

    attributes = {
      order: order,
      hidden: hidden,
      sort: choices[:sort].to_s.presence_in(sortable_columns.map(&:key)),
      direction: choices[:direction].to_s.presence_in(Sorting::DIRECTIONS),
      per_page: (choices[:per_page].to_i.presence_in(Pagination::DEFAULT_PER_PAGE_OPTIONS) if paged?),
      tab: choices[:tab].to_s.presence_in(Array(tabs&.choices&.keys)),
      density: choices[:density].to_s.presence_in(DENSITIES) || DENSITIES.first,
      row_numbers: ActiveModel::Type::Boolean.new.cast(choices[:row_numbers]).then { |shown| shown.nil? ? @row_numbers : shown },
      sticky_header: ActiveModel::Type::Boolean.new.cast(choices[:sticky_header]) == true,
      period: (choices[:period].to_s.presence_in(PERIODS.keys) || Period::DEFAULT_DAYS.to_s if period?),
      compare: (choices[:compare].to_s.presence_in(COMPARES) || Period::DEFAULT_COMPARE if period?),
      exclude: (choices[:exclude].to_s.presence_in(Period::EXCLUDES.keys) if period?)
    }
    return reset! if attributes == defaults

    @setting ||= ListSetting.new(list: key)
    @setting.update!(attributes)
  end

  def reset!
    setting&.destroy
    @setting = nil
  end

  private

  # A column the file no longer lets sort can't be a list's sort, even if
  # the file or a saved setting still names it.
  def sortable_column(key)
    column = @definitions[key.to_s]
    column if column&.sortable?
  end

  # A report's figures are defined beside its breakdowns, so the file names
  # the report rather than repeating them.
  def columns_definition(definition)
    definition[:columns_from] ? definition[:columns_from].constantize.layout_columns : definition.fetch(:columns)
  end

  def defaults
    column = sortable_column(@default_sort) || sortable_columns.first
    {order: @definitions.keys, hidden: [], sort: column&.key, direction: column&.sort,
     per_page: (@default_per_page if paged?), tab: nil, density: DENSITIES.first,
     row_numbers: @row_numbers, sticky_header: false,
     period: (Period::DEFAULT_DAYS.to_s if period?), compare: (Period::DEFAULT_COMPARE if period?), exclude: nil}
  end
end
