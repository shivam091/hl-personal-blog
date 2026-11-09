# encoding: UTF-8

require "csv"

# Reports are re-fetched for recent days because their figures keep
# settling for a few days, so syncing updates rows in place instead of
# adding duplicates.
module DailyStat
  extend ActiveSupport::Concern

  # Enough to spare a query for every day, few enough that a backfill of
  # months doesn't hold every stored row in memory at once.
  SYNC_DAYS = 31

  included do
    field :date, type: Date
    validates :date, presence: true
  end

  class_methods do
    # Per model, since what makes a row unique differs from report to report.
    def key_fields(*fields)
      @key_fields = [:date, *fields]
    end

    # Scoped when a model holds several reports' rows, so one report's row is
    # never matched against another's.
    def sync(rows, result = SyncResult.empty, scope: all)
      rows.group_by { |row| row[:date] }.each_slice(SYNC_DAYS) do |days|
        existing = scope.where(:date.in => days.map(&:first)).index_by do |stat|
          key_of(stat)
        end
        days.each do |_, day_rows|
          day_rows.each do |row|
            sync_row(existing[key_of(row)] || new, row, result)
          end
        end
      end
      result
    end

    def to_csv(stats)
      columns = fields.keys - %w[_id]
      CSV.generate do |csv|
        csv << columns.map { |name| human_attribute_name(name) }
        stats.each do |stat|
          csv << columns.map { |name| csv_value(stat[name]) }
        end
      end
    end

    private

    def csv_value(value)
      case value
      when Date then value.iso8601
      when Hash, Array then value.to_json
      else value
      end
    end

    def key_of(record)
      @key_fields.map { |field| record[field] }
    end

    def sync_row(stat, row, result)
      stat.assign_attributes(row)
      return result.unchanged += 1 unless stat.new_record? || stat.changed?

      outcome = stat.new_record? ? :created : :updated
      if stat.save
        result[outcome] += 1
      else
        result.errors << "#{key_of(stat).compact.join(" ")}: #{stat.errors.full_messages.to_sentence}"
      end
    end
  end
end
