# encoding: UTF-8

# Kept in the URL like any list state, so picking another period or country
# keeps the buckets chosen.
class ChartGranularity
  class << self
    # Weeks start on Monday, as the blog's weekly counts do; the Google
    # reports start them on Sunday, as Search Console's do.
    def buckets(week_start)
      {
        "day" => ->(date) { date },
        "week" => ->(date) { date.beginning_of_week(week_start) },
        "month" => ->(date) { date.beginning_of_month },
        "year" => ->(date) { date.beginning_of_year }
      }.freeze
    end
  end

  BUCKETS = buckets(:monday)
  OPTIONS = BUCKETS.keys.map { |bucket| [bucket.capitalize, bucket] }.freeze

  # A bucket only sorts a period's days into groups when the period is longer
  # than the bucket, so a week of days has no use for weeks, months or years.
  LENGTHS = {"day" => 1, "week" => 7, "month" => 31, "year" => 366}.freeze

  # In days, as with more of them the bars are too thin to tell apart.
  OPENS_UP_TO = {"day" => 31, "week" => 184}.freeze

  # Mixpanel, Bing, messages and the other sources begun with the new domain
  # have nothing older to chart, and counting the days before would open a
  # year on the single bar of its last weeks.
  NEW_SOURCES_SINCE = Date.new(2026, 12, 5)

  class << self
    def opening(period, least: "day", since: nil)
      return least unless period

      known = if since && since.between?(period.from, period.to)
        (period.to - since).to_i + 1
      else
        period.days
      end
      fits = OPENS_UP_TO.find { |_, days| known <= days }&.first || "month"
      [fits, least].max_by { |bucket| BUCKETS.keys.index(bucket) }
    end

    # Without the least, a period too short for the others would have no
    # bucket at all.
    def allowed(period, least: "day")
      buckets = BUCKETS.keys.drop(BUCKETS.keys.index(least))
      return buckets unless period

      buckets.select do |bucket|
        bucket == least || period.days > LENGTHS.fetch(bucket)
      end
    end

    # Nothing to choose between while only one makes sense.
    def options(period, least: "day")
      allowed = allowed(period, least: least)
      if allowed.size > 1
        OPTIONS.select { |_, bucket| allowed.include?(bucket) }
      else
        []
      end
    end

    # Years carried over to a week, say, would sum the whole of it into one bar.
    def clamp(bucket, period, least: "day", since: nil)
      bucket.presence_in(allowed(period, least: least)) ||
        opening(period, least: least, since: since)
    end
  end

  attr_reader :by, :param

  # Its own param lets a card be switched without switching the others on
  # its page.
  def initialize(params, period: nil, param: :by, default: nil, since: nil)
    @param = param
    @default = self.class.clamp(default, period, since: since)
    @by = params[param].presence_in(self.class.allowed(period)) || @default
  end

  def query
    by == @default ? {} : {param => by}
  end

  def per
    by.to_sym
  end

  def dates(dates)
    dates.map(&BUCKETS.fetch(by)).uniq
  end

  # The period compared with has dates of its own, so this one's can't bucket
  # its figures.
  def sums_for(period, values)
    sums((period.from..period.to).to_a, values)
  end

  # Nil where every day in a bucket is, so a bucket nothing was synced for
  # isn't drawn as a real zero.
  def sums(dates, values)
    bucketed(dates, values, &:sum)
  end

  # For a count of how things stood each day, such as pages indexed, which
  # added up would count the same page once for every day.
  def latest(dates, values)
    bucketed(dates, values, &:last)
  end

  def averages(dates, values)
    bucketed(dates, values) { |known| known.sum.fdiv(known.size).round(1) }
  end

  # Left on its own day, a marker would miss the bar that day is summed into.
  def events(events)
    events.each_with_object({}) do |(date, names), buckets|
      (buckets[BUCKETS.fetch(by).(date)] ||= []).concat(names)
    end
  end

  private

  def bucketed(dates, values)
    dates.each_index.group_by { |index| BUCKETS.fetch(by).(dates[index]) }.values.map do |indexes|
      values.values_at(*indexes).compact.then do |known|
        yield known if known.any?
      end
    end
  end
end
