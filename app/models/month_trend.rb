# encoding: UTF-8

require "csv"

# The months up to the one reviewed, side by side, since a span against the one before can't tell a steady climb from
# a single good month.
class MonthTrend
  # One more than a year, so the same month a year earlier is on it.
  MONTHS = 13

  Measure = Struct.new(:label, :values, keyword_init: true) do
    def any?
      values.any? { |value| value.to_i.positive? }
    end
  end

  attr_reader :period

  def initialize(to:, today: Date.current)
    from = [(to << (MONTHS - 1)).beginning_of_month, Period::START].max
    @period = Period.new(
      {from: from.iso8601, to: to.iso8601, compare: "off"},
      today: today
    )
    @by_month = ChartGranularity.new({}, default: "month", period: @period)
  end

  def months
    @months ||= dates.map(&:beginning_of_month).uniq
  end

  # A single month has nothing to be set beside.
  def any?
    months.size > 1
  end

  # The last month reads low while its days are still coming.
  def unfinished?
    period.to != period.to.end_of_month
  end

  def estimated?
    period.from < BlogStats::VIEWS_SINCE
  end

  def readers
    @readers ||= [measure("Views", BlogStats.new(period).daily(:views)), measure("Mixpanel sessions", Mixpanel::Report.new(period).daily(:sessions))]
  end

  def clicks
    @clicks ||= [
      *engines.map do |engine|
        measure("#{engine.class::NAME} clicks", engine.daily(:clicks))
      end,
      (measure("Google AI clicks", ai.daily_clicks) if ai.any?)
    ].compact
  end

  def impressions
    @impressions ||= [
      *engines.map do |engine|
        measure("#{engine.class::NAME} impressions", engine.daily(:impressions))
      end,
      (measure("Google AI impressions", ai.daily) if ai.any?),
      # A citation is the blog being shown in an answer, so it sits with the
      # impressions.
      (measure("Bing AI citations", bing_ai.daily_citations) if bing_ai.any?)
    ].compact
  end

  def to_csv
    measures = [*readers, *clicks, *impressions]
    CSV.generate do |csv|
      csv << ["Month", *measures.map(&:label)]
      months.each_with_index do |month, index|
        csv << [
          month.strftime("%Y-%m"),
          *measures.map { |measure| measure.values[index] }
        ]
      end
    end
  end

  private

  def dates
    (period.from..period.to).to_a
  end

  def ai
    @ai ||= Google::SearchConsole::GenerativeAiSummary.new(period)
  end

  def bing_ai
    @bing_ai ||= Bing::AiSearch.new(period)
  end

  # An engine never synced is left out rather than drawn as sending nobody.
  def engines
    @engines ||= [Google::SearchConsole::Summary, Bing::Insights, Yandex::Insights].map do |summary|
      summary.new(period)
    end.select(&:any?)
  end

  def measure(label, daily)
    Measure.new(label: label, values: @by_month.sums(dates, daily))
  end
end
