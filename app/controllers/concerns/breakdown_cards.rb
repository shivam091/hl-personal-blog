# encoding: UTF-8

# So a breakdown reads the same whichever search engine it came from. Has to
# be included after DailyReport, or its load_page would be overridden.
module BreakdownCards
  extend ActiveSupport::Concern

  # The edges are where a result stops being on the first screen.
  POSITION_BUCKETS = {
    "Top 3" => (0...4),
    "4–10" => (4...11),
    "11–20" => (11...21),
    "21 and below" => (21..Float::INFINITY)
  }.freeze

  private

  def load_page
    super
    return if unanswerable_search

    load_country_map if @breakdown.key == "countries"
    @breakdown_charts = breakdown_charts
  end

  # Every row rather than a page of them, since a share or a spread is
  # only true of the whole.
  def breakdown_charts
    case @breakdown.key
    when "devices", "appearances"
      rows = @all_rows_scope.to_a
      key = @breakdown.keys.first
      {
        kind: :shares,
        shares: self.class::METRICS.first(2).map do |metric|
          [
            metric,
            rows.to_h do |row|
              [row[key].to_s.humanize.presence || "(not set)", row.value(metric.field).to_i]
            end
          ]
        end
      } if rows.any?
    when "queries"
      rows = @all_rows_scope.to_a
      {kind: :positions, buckets: position_buckets(rows)} if rows.any?
    end
  end

  # Weighted by impressions, since a query seen once at position 40 says
  # less about where the blog stands than one seen thousands of times.
  def position_buckets(rows)
    buckets = POSITION_BUCKETS.keys.index_with(0)
    rows.each do |row|
      position = row.value(:position)
      next if position.nil?

      bucket = POSITION_BUCKETS.find { |_, range| range.cover?(position) }&.first
      buckets[bucket] += row.value(:impressions).to_i if bucket
    end
    buckets
  end

  # Every country rather than a page of them. The earlier period only
  # where the list shows a change, so a first sync isn't read as a jump.
  def load_country_map
    figures = ->(rows) {
      rows.to_h do |row|
        [
          row[:country],
          {
            clicks: row.value(:clicks).to_i,
            impressions: row.value(:impressions).to_i
          }
        ]
      end
    }
    current = figures.(@all_rows_scope.to_a)
    previous = if @previous_rows
      criteria = previous_rows_criteria(@period.previous)
      figures.(criteria.klass.grouped(criteria, by: [:country]))
    end
    @country_map = self.class::METRICS.first(2).map do |metric|
      [
        metric,
        current.transform_values { |figure| figure[metric.field] },
        previous&.transform_values { |figure| figure[metric.field] }
      ]
    end
  end
end
