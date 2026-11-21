# encoding: UTF-8

module Mixpanel
  module Exports
    class Events < Base
      TABLES = {
        "events" => ["Events", "Every event name the search finds, commonest first, with the sessions and visitors that sent it"]
      }.freeze

      # Both periods come from the same search, so a change compares like with like.
      def initialize(rows, total:, previous_rows: nil, previous_total: nil)
        @rows = rows
        @total = total
        @before = (previous_rows || []).index_by { |row| row[:name] }
        @previous = previous_total
        @options = {}
      end

      def events(csv)
        csv << ["Event", "Count", "Sessions", "Visitors", "Per session"]
        [
          ["Total", @total, previous],
          *@rows.map { |row| [row[:name], row, @before[row[:name]]] }
        ].each do |name, row, was|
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
