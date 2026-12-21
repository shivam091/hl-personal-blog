# encoding: UTF-8

# Kept on the server rather than in the browser, so a screen looks the same
# on every device. Backend-owned, so it may have its own index.
class ScreenSetting
  include Mongoid::Document

  field :screen, type: String
  # Every item the screen had when saved, so one added later can be told
  # apart from one hidden on purpose.
  field :order, type: Array, default: []
  field :hidden, type: Array, default: []
  # Kept as Period names them, so a saved default and a link mean the same thing.
  field :period, type: String
  field :compare, type: String
  field :exclude, type: String

  # Nil on the dashboard, which has no rows.
  field :density, type: String
  field :sort, type: String
  field :direction, type: String
  field :per_page, type: Integer
  field :tab, type: String
  field :row_numbers, type: Boolean
  field :sticky_header, type: Boolean

  # Nil on a list, whose charts always fit their bars to the period.
  field :granularity, type: String

  index({screen: 1}, unique: true)

  validates :screen, presence: true, inclusion: {in: ->(_) { ScreenLayout.keys }}
  validates :direction, inclusion: {in: Sorting::DIRECTIONS}, allow_nil: true
  validates :per_page, inclusion: {in: Pagination::DEFAULT_PER_PAGE_OPTIONS}, allow_nil: true
end
