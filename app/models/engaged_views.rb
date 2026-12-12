# encoding: UTF-8

# Bots in ordinary browsers on home addresses pass every other check, so only the gap between these and all views
# gives them away.
class EngagedViews
  # Any other order would break the counts, since each step includes the ones before it.
  STEPS = {
    "time" => "Open for 5 seconds",
    "scroll" => "Scrolled",
    "move" => "Moved the pointer",
    "action" => "Clicked, touched or typed"
  }.freeze
  # Scrolling doesn't count, because browsers and scripts do it without a reader.
  ENGAGED_STEP = "move"
  STEPS_TO_ENGAGED = STEPS.keys.take_while { |step| step != ENGAGED_STEP }.push(ENGAGED_STEP).freeze

  attr_reader :stats, :period, :dates

  def initialize(stats, period = stats.period)
    @stats = stats
    @period = period
    @dates = (period.from..period.to).to_a
  end

  def since
    return @since if defined?(@since)

    @since = PageView.engaged_first_day
  end

  def by_country?
    (period.country || stats.country).present?
  end

  # Without a country on them, setting them against one country's views would mislead.
  def any?
    !by_country? && daily.any?
  end

  def complete?
    any? && since <= dates.first
  end

  def daily
    @daily ||= counted_from(since, ENGAGED_STEP)
  end

  def total
    daily.compact.sum
  end

  # Views from before counting began would make the share read low.
  def views
    stats.daily(:views, period).zip(daily).sum { |views, engaged| engaged ? views.to_i : 0 }
  end

  # Days with only the engaged count would show the other steps as equal to it.
  def steps_since
    return @steps_since if defined?(@steps_since)

    @steps_since = PageView.engagement_first_day
  end

  def steps?
    any? && steps_since.present? && steps_since <= dates.last
  end

  def step_daily(step)
    (@step_daily ||= {})[step] ||= counted_from(steps_since, step)
  end

  def step_total(step)
    step_daily(step).compact.sum
  end

  # Views from before the steps were counted would make every share read low.
  def step_views
    stats.daily(:views, period).zip(step_daily(ENGAGED_STEP)).sum { |views, counted| counted ? views.to_i : 0 }
  end

  # Stacking the steps as counted would add the same view up to four times.
  def furthest_daily(step)
    following = STEPS.keys[STEPS.keys.index(step) + 1]
    return step_daily(step) unless following

    step_daily(step).zip(step_daily(following)).map { |count, further| [count - further, 0].max if count }
  end

  # Without the start date, a partly counted period would read as a whole one.
  def span
    since > dates.first ? "since #{I18n.l(since)}" : period.to_s
  end

  private

  def counts
    @counts ||= PageView.engagement_daily(period)
  end

  # A zero before counting began would read as nobody reading.
  def counted_from(first, step)
    dates.map { |date| counts.dig(date.iso8601, step).to_i if first && date >= first && period.covers?(date) }
  end
end
