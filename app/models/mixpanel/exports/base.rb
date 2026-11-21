# encoding: UTF-8

require "csv"

module Mixpanel
  module Exports
    # Every row rather than the top ones shown, so what's on the page can be taken
    # away whole, and changes worded as the other exports word them, so all read
    # alike.
    class Base
      class << self
        def for(page)
          "Mixpanel::Exports::#{page.to_s.camelize}".safe_constantize
        end
      end

      attr_reader :report, :previous

      def initialize(report, **options)
        @report = report
        @previous = report.previous
        @options = options
      end

      def to_csv(key)
        CSV.generate { |csv| public_send(key.to_s.tr("-", "_"), csv) }
      end

      private

      def compared?
        !previous.nil?
      end

      # Plain without an earlier period holding data, so a first one doesn't read as
      # all new.
      def cell(value, earlier)
        CompareChange.cell(value, earlier, compare: compared?)
      end

      def rate(value)
        value&.round(4)
      end

      def seconds(value)
        value&.round(1)
      end

      # The earlier rows come uncut, so one outside their top ones isn't taken for
      # new.
      def breakdown(csv, label, rows, total:, before_rows: nil, before_total: nil)
        before = (before_rows || []).index_by(&:key)
        csv << [label, "Sessions", "Visitors", "Engagement rate", "Reading per session (s)", "Goal sessions"]
        [
          ["Total", total, before_total],
          *rows.map { |row| [row.key, row, before[row.key]] }
        ].each do |name, row, was|
          csv << [name, cell(row.sessions, was&.sessions), cell(row.visitors, was&.visitors), cell(rate(row.engagement_rate), rate(was&.engagement_rate)),
            cell(seconds(row.seconds_per_session), seconds(was&.seconds_per_session)), cell(row.goals, was&.goals)]
        end
      end

      # Blank on a day Mixpanel hasn't synced, so it isn't read as a day of none.
      def daily(csv, columns)
        csv << ["Date", *columns.keys]
        report.dates.each_with_index do |date, index|
          csv << [date.iso8601, *columns.values.map { |values| values[index] }] if report.period.covers?(date)
        end
      end
    end
  end
end
