# encoding: UTF-8

module Yandex
  # Kept apart from the figures the reports read, since a query's total is over
  # every page exported so far, and pages are exported a few at a time.
  class ExportedRow
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_exported_rows"

    REPORTS = {
      "page" => %i[page page_path],
      "query" => %i[query],
      "query_page" => %i[query page page_path]
    }.freeze

    field :page, type: String
    field :page_path, type: String
    field :query, type: String
    field :region, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0
    field :position, type: Float

    key_fields :page, :query, :region

    index({date: 1, page: 1, query: 1, region: 1}, {unique: true})

    validates :page, presence: true

    class << self
      # A day the sync brought is left alone, as it covers every page where the
      # exports cover only those asked about.
      def add_up(dates)
        result = SyncResult.empty
        rows = where(:date.in => dates).to_a
        REPORTS.each do |report, names|
          synced = Stat.whole.where(report: report, :date.in => dates).distinct(:date).to_set(&:to_date)
          totals = rows.reject { |row| synced.include?(row.date) }.group_by do |row|
            [row.date, *names.map { |name| row[name] }]
          end
          Stat.sync(
            totals.map do |(date, *values), found|
              {
                report: report,
                date: date,
                exported: true,
                **names.zip(values).to_h,
                **total(found)
              }
            end,
            result,
            scope: Stat.where(report: report)
          )
        end
        result
      end

      private

      # Averaged over impressions, as Yandex's own average is.
      def total(rows)
        placed = rows.select { |row| row.position && row.impressions.positive? }
        shown = placed.sum(&:impressions)
        {
          clicks: rows.sum(&:clicks),
          impressions: rows.sum(&:impressions),
          position: (placed.sum { |row| row.position * row.impressions } / shown if shown.positive?)
        }
      end
    end
  end
end
