# encoding: UTF-8

module Mixpanel
  module Exports
    class Events < Base
      TABLES = {
        "events" => ["Events", "Every event name the search finds, commonest first, with the sessions and visitors that sent it"]
      }.freeze

      # The rows are the search's aggregate hashes and their totals, as the page works them out, each period by the
      # same search. previous_total stands in for the earlier period, nil when nothing was stored then.
      def initialize(rows, total:, previous_rows: nil, previous_total: nil)
        @rows = rows
        @total = total
        @before = (previous_rows || []).index_by { |row| row[:name] }
        @previous = previous_total
        @options = {}
      end

      # The total first, then each name beside the same name's figures in the earlier period.
      def events(csv)
        csv << ["Event", "Count", "Sessions", "Visitors", "Per session"]
        [["Total", @total, previous], *@rows.map { |row| [row[:name], row, @before[row[:name]]] }].each do |name, row, was|
          csv << [name, cell(row[:count], was&.dig(:count)), cell(row[:sessions], was&.dig(:sessions)), cell(row[:visitors], was&.dig(:visitors)),
            cell(per_session(row), (per_session(was) if was))]
        end
      end

      private

      def per_session(row)
        row[:count].fdiv(row[:sessions]).round(2) if row[:sessions].positive?
      end
    end
  end
end
