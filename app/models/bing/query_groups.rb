# encoding: UTF-8

module Bing
  # Bing's queries sorted the way Search Console's are, so branded searches
  # and intents read alike for both engines.
  class QueryGroups < Google::SearchConsole::QueryGroups
    # On the day each week's queries are dated, and nil on the days between,
    # so a chart by week adds them up and one by day doesn't read the gaps as
    # days without searches.
    def daily_brand(field)
      rows = Stat.grouped(period.apply(Stat.queries), by: [:date, :query]).to_a
      dates = (period.from..period.to).to_a
      dated = Stat.reported_weeks(period).to_set
      [BRANDED, NON_BRANDED].index_with do |name|
        figures = rows.select { |row| brand(row[:query]) == name }.group_by(&:date).transform_values do |day|
          day.sum(&field)
        end
        dates.map { |date| figures.fetch(date, 0) if dated.include?(date) }
      end
    end

    private

    def rows
      @rows ||= Stat.grouped(period.apply(Stat.queries), by: [:query]).to_a
    end
  end
end
