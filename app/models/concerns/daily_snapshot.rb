# encoding: UTF-8

# For reports a source answers only as they stand now, with no history: a
# copy kept per day the sync runs is the only way to see them change.
module DailySnapshot
  extend ActiveSupport::Concern
  include DailyStat

  class_methods do
    # A day's copy is the source's latest answer that day, so a row it has
    # stopped giving since an earlier run the same day goes, while other
    # days' copies stay as they were.
    def snapshot(rows, result = SyncResult.empty, date: Date.current)
      rows = rows.map { |row| row.merge(date: date) }
      sync(rows, result)
      kept = rows.map { |row| key_of(row) }
      where(date: date).each { |stat| stat.delete unless kept.include?(key_of(stat)) }
      result
    end

    def latest_date
      order(date: :desc).pick(:date)
    end

    def latest
      (date = latest_date) ? where(date: date) : none
    end
  end
end
