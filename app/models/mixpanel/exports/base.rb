# encoding: UTF-8

require "csv"

module Mixpanel
  module Exports
    # A Mixpanel tab's tables and charts as CSV, one export per key, so what's on the page can be taken away whole:
    # every row rather than the top ones shown, the total first, and each figure beside its change from the period
    # compared with, worded as the other exports word it. A tab's exports are its subclass's TABLES, each written by
    # the method of the same name (dashes as underscores), which adds rows to the CSV it is handed.
    class Base
      # The class holding a tab's exports, or nil for a tab without any.
      def self.for(page)
        "Mixpanel::Exports::#{page.to_s.camelize}".safe_constantize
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

      # A figure beside its change, as the table shows it; plain without an earlier period holding data.
      def cell(value, earlier)
        CompareChange.cell(value, earlier, compare: compared?)
      end

      def rate(value)
        value&.round(4)
      end

      def seconds(value)
        value&.round(1)
      end

      # The columns every session breakdown has, as the _breakdown partial shows them, its total first. total and
      # before_total are Rows; before_rows the earlier period's rows, uncut, so a row outside its top ones isn't new.
      def breakdown(csv, label, rows, total:, before_rows: nil, before_total: nil)
        before = (before_rows || []).index_by(&:key)
        csv << [label, "Sessions", "Visitors", "Engagement rate", "Reading per session (s)", "Goal sessions"]
        [["Total", total, before_total], *rows.map { |row| [row.key, row, before[row.key]] }].each do |name, row, was|
          csv << [name, cell(row.sessions, was&.sessions), cell(row.visitors, was&.visitors), cell(rate(row.engagement_rate), rate(was&.engagement_rate)),
            cell(seconds(row.seconds_per_session), seconds(was&.seconds_per_session)), cell(row.goals, was&.goals)]
        end
      end

      # A chart's figures by day, a column per line, as plotted: blank on a day Mixpanel hasn't synced.
      def daily(csv, columns)
        csv << ["Date", *columns.keys]
        report.dates.each_with_index { |date, index| csv << [date.iso8601, *columns.values.map { |values| values[index] }] }
      end
    end
  end
end
