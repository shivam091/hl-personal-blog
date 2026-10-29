# encoding: UTF-8

# A span's views, and bot hits even all time, are only stored as days inside
# the document, which the database can't sort by.
module ListPeriodCounts
  extend ActiveSupport::Concern

  private

  def load_list_period
    @period = ListPeriod.new(params)
  end

  # Sorted here, since the database can't sort on a sum of a document's
  # days; the tiebreaker stays ascending, as Sorting keeps it.
  # A counted column's stored total is all time, so sorting a span by it
  # would order pages by figures the list isn't showing.
  def sorted_within(scope, counted:)
    key = lambda do |record|
      value = if Array(counted).include?(@sorting.column)
        yield(record, @sorting.column)
      else
        record.public_send(@sorting.column)
      end
      [value.nil? ? 0 : 1, value]
    end
    rows = scope.to_a.sort do |a, b|
      order = key.(a) <=> key.(b)
      order = -order if @sorting.direction == "desc"
      order.nonzero? || a.id <=> b.id
    end
    LoadedRows.new(rows)
  end

  def export_filename(name)
    "#{name}-#{@period.all_time? ? Date.current.iso8601 : "#{@period.from.iso8601}-to-#{@period.to.iso8601}"}.csv"
  end
end
