# encoding: UTF-8

# For reports a source answers only as they stand now, with no history: a
# copy kept per day the sync runs is the only way to see them change.
module DailySnapshot
  extend ActiveSupport::Concern
  include DailyStat

  included do
    field :read_at, type: Time
  end

  class_methods do
    # A row the source stops giving later the same day stays in that day's
    # copy, since it did stand that day.
    def snapshot(rows, result = SyncResult.empty, date: Date.current)
      rows = rows.map { |row| row.merge(date: date) }
      sync(rows, result)
      # Set apart from the sync, which would count every row as updated.
      read_at = Time.current.floor(3)
      keys = rows.to_set { |row| key_of(row) }
      where(date: date).select { |stat| keys.include?(key_of(stat)) }.map(&:id).then do |ids|
        where(:_id.in => ids).update_all(read_at: read_at)
      end
      Bing::SnapshotCheck.new(
        _id: collection_name.to_s,
        date: date,
        read_at: read_at
      ).upsert
      result
    end

    # From the check where there is one, since an empty answer leaves no rows
    # to date it by.
    def latest_date
      last_check&.date || order(date: :desc).pick(:date)
    end

    def latest
      if last_check
        return where(date: last_check.date, read_at: last_check.read_at)
      end

      (date = latest_date) ? where(date: date) : none
    end

    private

    def last_check
      Bing::SnapshotCheck.where(_id: collection_name.to_s).first
    end
  end
end
