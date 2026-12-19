# encoding: UTF-8

# So a figure can't be worked out one way for Bing and another for Yandex.
# The including class gives stats, as each engine has a database of its own.
module EngineInsights
  extend ActiveSupport::Concern
  include SearchSummary

  included do
    attr_reader :period
  end

  def initialize(period)
    @period = period
  end

  def any?
    stats.exists?
  end

  # Nil on days not synced, so a gap in the import isn't drawn as no clicks.
  def daily(field, within = period)
    @daily_rows ||= {}
    rows = @daily_rows[within.key] ||= stats.grouped(within.apply(stats.site_totals), by: [:date]).index_by(&:date)
    (within.from..within.to).map { |date| rows[date]&.value(field) }
  end

  def queries(within = period)
    @queries ||= {}
    @queries[within.key] ||= stats.grouped(within.apply(stats.queries), by: [:query]).to_a
  end

  def pages(within = period)
    @pages ||= {}
    @pages[within.key] ||= stats.grouped(within.apply(stats.pages), by: [:page_path]).index_by do |row|
      row[:page_path]
    end
  end

  private

  def write_engines_csv(csv, engines)
    name = self.class::NAME
    csv << ["Page", "#{name} clicks", "Google clicks", "#{name} share of clicks", "#{name} impressions", "Google impressions",
      "#{name} position", "Google position"]
    engines.pages(limit: nil).each do |row|
      csv << [row.key, row.engine_clicks, row.google_clicks, row.engine_share&.round(4), row.engine_impressions, row.google_impressions,
        row.engine_position&.round(1), row.google_position&.round(1)]
    end
  end

  def write_visits_csv(csv, visits)
    name = self.class::NAME
    csv << ["Date", "#{name} clicks", "Visits from #{name}"]
    (period.from..period.to).zip(daily(:clicks), visits.daily).each do |date, clicks, sessions|
      csv << [date.iso8601, clicks, sessions] if period.covers?(date)
    end
  end
end
