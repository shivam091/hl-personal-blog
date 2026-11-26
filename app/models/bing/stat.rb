# encoding: UTF-8

module Bing
  # Copied from Bing Webmaster Tools, which keeps only months of figures and
  # can't be read beside the blog's own traffic. Three reports share the
  # collection: the site's daily totals, and pages and queries, which Bing
  # refreshes once a week. Its API gives no country or device split, which is
  # why BreakdownTotal is apart.
  class Stat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_stats"

    REPORTS = %w[site page query].freeze

    # Position is weighted by impressions, as Bing averages it, and only over
    # rows that have one, since the site's daily totals come without.
    GROUP_SUMS = {
      clicks: "$clicks",
      impressions: "$impressions",
      weighted_position: {"$multiply" => [{"$ifNull" => ["$position", 0]}, "$impressions"]},
      positioned_impressions: {"$cond" => [{"$gt" => ["$position", nil]}, "$impressions", 0]}
    }.freeze
    GROUP_DERIVED = {
      "ctr" => {"$cond" => [{"$gt" => ["$impressions", 0]}, {"$divide" => ["$clicks", "$impressions"]}, 0]},
      "position" => {"$cond" => [{"$gt" => ["$positioned_impressions", 0]}, {"$divide" => ["$weighted_position", "$positioned_impressions"]}, nil]}
    }.freeze

    field :report, type: String
    field :page, type: String
    # The blog names pages by path, so this is what the two sources join on.
    field :page_path, type: String
    field :query, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0
    # Over impressions, as Search Console's is, so the two engines' positions
    # compare; Bing's over clicks differs, so it's kept apart.
    field :position, type: Float
    field :click_position, type: Float

    key_fields :report, :page, :query

    index({report: 1, date: 1})
    index({report: 1, page_path: 1, date: 1})
    index({report: 1, query: 1, date: 1})

    validates :report, inclusion: {in: REPORTS}

    scope :site_totals, -> { where(report: "site") }
    scope :pages, -> { where(report: "page") }
    scope :queries, -> { where(report: "query") }

    class << self
      def grouped(criteria, by:)
        GroupedScope.new(
          criteria,
          keys: by,
          sums: GROUP_SUMS,
          derived: GROUP_DERIVED,
          row_class: Google::SearchConsole::Performance::Total
        )
      end

      # Bing gives a week nothing was shown in no rows, so it's known either by
      # the other report's rows or by the site's own seven days all being empty.
      # A week is dated the day after it ends.
      def reported_weeks(period)
        weeks = period.apply(where(:report.in => %w[page query])).distinct(:date).map(&:to_date)
        shown = site_totals.where(date: (period.from - 7)..period.to).pluck(:date, :impressions).to_h
        empty = period.covered.select do |date|
          date.friday? && ((date - 7)...date).all? { |day| shown[day]&.zero? }
        end
        weeks | empty
      end

      # Bing gives the site's own days no position, only its queries.
      def site_position(period)
        grouped(period.apply(queries), by: []).totals.position
      end

      # Bing dates a week the day after it ends. A single point a week would
      # leave the other six days reading as missing.
      def weekly_positions(period, by:)
        bucket = DailyReport::CHART_BUCKETS.fetch(by)
        weeks = grouped(period.apply(queries), by: [:date]).to_a.each_with_object({}) do |week, found|
          days = ((week.date - 7)...week.date).select do |day|
            day >= period.from
          end
          days = [days.last || period.from] unless by == "day" && days.any?
          days.each { |day| (found[bucket.(day)] ||= []) << week }
        end
        weeks.transform_values do |rows|
          positioned = rows.sum { |row| row[:positioned_impressions] }
          rows.sum { |row| row[:weighted_position] }.fdiv(positioned) if positioned.positive?
        end.compact
      end

      # By impressions rather than clicks, since a blog Bing barely sends
      # anyone to has queries it shows for long before any it's clicked on.
      def top(field, limit:, since: 90.days.ago.to_date)
        scope = field == :query ? queries : pages
        scope.where(:date.gte => since, field.ne => nil).pluck(field, :impressions)
          .each_with_object(Hash.new(0)) do |(name, impressions), totals|
            totals[name] += impressions.to_i
          end
          .sort_by { |name, impressions| [-impressions, name] }.first(limit).map(&:first)
      end
    end
  end
end
