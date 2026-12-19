# encoding: UTF-8

module Yandex
  # So branded searches and intents read alike for every engine.
  class QueryGroups < Google::SearchConsole::QueryGroups
    # Nil on days from before Yandex gave any queries as well as days not
    # synced, since the site's days reach further back than its queries.
    def daily_brand_clicks
      rows = Stat.grouped(period.apply(Stat.queries), by: [:date, :query]).to_a
      first = Stat.queries.whole.min(:date)&.to_date
      synced = Stat.grouped(period.apply(Stat.site_totals), by: [:date]).to_set(&:date)
      dates = (period.from..period.to).to_a
      [BRANDED, NON_BRANDED].index_with do |name|
        clicks = rows.select { |row| brand(row[:query]) == name }.group_by(&:date).transform_values do |day|
          day.sum(&:clicks)
        end
        dates.map do |date|
          if first && date >= first && synced.include?(date)
            clicks.fetch(date, 0)
          end
        end
      end
    end

    private

    def rows
      @rows ||= Stat.grouped(period.apply(Stat.queries), by: [:query]).to_a
    end
  end
end
