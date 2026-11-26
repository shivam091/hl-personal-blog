# encoding: UTF-8

# So Bing's graphs of the whole site read the same on every tab that has one.
module WeeklyPosition
  private

  def with_weekly_position(values, period, by)
    positions = Bing::Stat.weekly_positions(period, by: by)
    values.to_h do |start, row|
      position = positions[start]
      # Bing's own row would read the clicks of days not synced as none.
      [start, position ? (row || GroupedScope::Row.new({})).merge(position: position) : row]
    end
  end
end
