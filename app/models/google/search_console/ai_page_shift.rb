# encoding: UTF-8

module Google
  module SearchConsole
    # Pages that came into or left AI answers between two uploads. Each upload
    # totals its pages over its own range, and ranges differ in length, so
    # pages are compared by impressions a day.
    class AiPageShift
      # As AI gaps judges a page lent on rather than mentioned in passing.
      MIN_IMPRESSIONS = AiGaps::MIN_AI_IMPRESSIONS
      # Exports cover months and uploads come days apart, so the one just
      # before shares nearly every day and would show next to no change.
      MIN_DAYS_APART = 28
      SHOWN = 5

      Row = Struct.new(:path, :before, :now, :before_per_day, :now_per_day, keyword_init: true) do
        def change
          now_per_day - before_per_day
        end
      end

      attr_reader :upload, :earlier

      # The newest upload ending a month or more before this one, or failing
      # that the newest before it at all.
      def initialize(uploads, upload = uploads.first)
        @upload = upload
        older = upload ? uploads.select { |other| other.to < upload.to } : []
        @earlier = older.find { |other| other.to <= upload.to - MIN_DAYS_APART } || older.first
      end

      def any?
        earlier.present?
      end

      def days_apart
        (upload.to - earlier.to).to_i if any?
      end

      def entered
        rows.select { |row| row.before.zero? && row.now >= MIN_IMPRESSIONS }.sort_by { |row| [-row.now_per_day, row.path] }.first(SHOWN)
      end

      def dropped
        rows.select { |row| row.now.zero? && row.before >= MIN_IMPRESSIONS }.sort_by { |row| [-row.before_per_day, row.path] }.first(SHOWN)
      end

      def risers
        moved.select { |row| row.change.positive? }.sort_by { |row| [-row.change, row.path] }.first(SHOWN)
      end

      def fallers
        moved.select { |row| row.change.negative? }.sort_by { |row| [row.change, row.path] }.first(SHOWN)
      end

      private

      # In both uploads, so a page that came or went is listed once, as such.
      def moved
        rows.select { |row| row.before.positive? && row.now.positive? && [row.before, row.now].max >= MIN_IMPRESSIONS }
      end

      def rows
        return [] unless any?

        @rows ||= begin
          now = pages(upload)
          before = pages(earlier)
          (now.keys | before.keys).map do |path|
            Row.new(path: path, before: before.fetch(path, 0), now: now.fetch(path, 0),
              before_per_day: before.fetch(path, 0).fdiv(earlier.days), now_per_day: now.fetch(path, 0).fdiv(upload.days))
          end
        end
      end

      def pages(of)
        GenerativeAiRow.of(of).where(breakdown: "pages").pluck(:label, :impressions).each_with_object(Hash.new(0)) do |(url, impressions), paths|
          path = GenerativeAiRow.page_path(url)
          paths[path] += impressions if path
        end
      end
    end
  end
end
