# encoding: UTF-8

# The consent figures the morning check judges, day by day, each against its usual: the middle of the days before.
# One routine for the check and the Consent report's chart of it, so the two can't disagree about a day.
# Worked out from the counts the frontend keeps rather than from stored snapshots, so a later Mixpanel resync of an
# earlier day moves its figure here too.
class ConsentDays
  # Two weeks at most, since a banner or tracking that breaks shows as a step change, not a drift.
  BASELINE_DAYS = 14
  MIN_BASELINE = 5
  # Below this many of the blog's own views, a day's share is a handful of readers' worth of noise.
  MIN_VIEWS = 50
  # Banners a day must show before its answer rate says anything.
  MIN_BANNERS = 20

  Day = Struct.new(
    :date,
    :views,
    :mixpanel_views,
    :states,
    :shown,
    :answered,
    keyword_init: true
  ) do
    # Nil on a day Mixpanel hasn't synced, so it doesn't read as Mixpanel missing every view.
    def mixpanel_ratio
      mixpanel_views.fdiv(views) if mixpanel_views && views >= MIN_VIEWS
    end

    # Only once views were told apart by whether the banner was due, as "unset" views could be either.
    def banner_per_pending
      shown.fdiv(pending) if split? && pending.positive?
    end

    def no_answer_share
      [shown - answered, 0].max.fdiv(shown) if shown >= MIN_BANNERS
    end

    def pending
      states["pending"].to_i
    end

    private

    def split?
      states["unset"].to_i.zero? &&
        %w[granted denied pending default unresolved].sum do |state|
          states[state].to_i
        end.positive?
    end
  end

  Rule = Struct.new(
    :name,
    :below,
    :limit,
    :note,
    :icon,
    :title,
    :detail,
    keyword_init: true
  ) do
    def crossed?(value, usual)
      line = limit.(usual)
      below ? value < line : value > line
    end
  end

  percent = ->(value) { "#{(value * 100).round}%" }
  RULES = {
    mixpanel_ratio: Rule.new(
      name: "Mixpanel's share of our views",
      below: true,
      limit: ->(usual) { usual * 0.7 },
      note: "Flagged below 70% of the usual. Days under #{MIN_VIEWS} of our views, or that Mixpanel hasn't yet synced whole, are left out.",
      icon: "alert-triangle",
      title: "Mixpanel is missing more views than usual",
      detail: ->(day, usual) {
        "Mixpanel counted #{percent.(day.mixpanel_ratio)} of our views, against a usual #{percent.(usual)}."
      }
    ),
    banner_per_pending: Rule.new(
      name: "Banners per view the banner was due on",
      below: true,
      limit: ->(usual) { usual * 0.4 },
      note: "Flagged below 40% of the usual. Days with no views from readers the banner was due to ask are left out.",
      icon: "cookie",
      title: "The cookie banner is showing less",
      detail: ->(day, usual) {
        "#{day.shown} banners for #{day.pending} views from readers it should ask, #{format("%.2f", day.banner_per_pending)} per view " \
          "against a usual #{format("%.2f", usual)}."
      }
    ),
    no_answer_share: Rule.new(
      name: "Banners left unanswered",
      below: false,
      limit: ->(usual) { usual + 0.25 },
      note: "Flagged 25 points above the usual. Only days with #{MIN_BANNERS} banners or more.",
      icon: "cookie",
      title: "More banners are going unanswered",
      detail: ->(day, usual) {
        "#{percent.(day.no_answer_share)} of banners got no answer, against a usual #{percent.(usual)}."
      }
    )
  }.freeze

  # Kept together, so a chart can't pair a day's figure with another day's usual or line; nil where any can't be said.
  Measure = Struct.new(
    :field,
    :rule,
    :dates,
    :values,
    :usual,
    :threshold,
    keyword_init: true
  ) do
    def flagged
      dates.each_index.filter_map do |index|
        value, before = values[index], usual[index]
        dates[index] if value && before && rule.crossed?(value, before)
      end
    end
  end

  attr_reader :dates

  def initialize(dates, today: Date.current)
    @dates = dates.to_a
    @today = today
  end

  def day(date)
    days[date]
  end

  def usual(field, date)
    values = ((date - BASELINE_DAYS)...date).filter_map do |earlier|
      days[earlier]&.public_send(field)
    end
    median(values) if values.size >= MIN_BASELINE
  end

  # A day left out shouldn't be flagged, but dropping it from the baseline too
  # would leave less to judge the others by.
  def measures(period = nil)
    RULES.map do |field, rule|
      usual = dates.map { |date| usual(field, date) }
      Measure.new(
        field: field,
        rule: rule,
        dates: dates,
        values: dates.map do |date|
          days[date].public_send(field) if period.nil? || period.covers?(date)
        end,
        usual: usual,
        threshold: usual.map { |value| rule.limit.(value) if value }
      )
    end
  end

  private

  # Every country's together, as views aren't split by consent per country; reaching back far enough for the
  # first date's usual.
  def days
    @days ||= begin
      from = dates.first - BASELINE_DAYS
      period = Period.new(
        {from: from.iso8601, to: dates.last.iso8601},
        today: @today
      )
      range = (from..dates.last).to_a
      views = range.zip(BlogStats.new(period).daily(:views, period, country: nil)).to_h
      tracked = range.zip(Mixpanel::Summary.new(period, likely_bots: true).daily_views).to_h
      # A sync can stop partway through a day, and the one that reaches the next day exports this one whole again,
      # so only days before Mixpanel's latest count; the rest would read as Mixpanel missing their last hours.
      latest = Mixpanel::Event.max(:date)&.to_date
      states = PageView.consent_daily(period)
      banners = banners_by_day(period)
      range.to_h do |date|
        shown, answered = banners.fetch(date.iso8601, [0, 0])
        mixpanel_views = tracked[date] if latest && date < latest
        [
          date,
          Day.new(
            date: date,
            views: views[date].to_i,
            mixpanel_views: mixpanel_views,
            states: states.fetch(date.iso8601, {}),
            shown: shown,
            answered: answered
          )
        ]
      end
    end
  end

  def banners_by_day(period)
    ConsentChoice.within(period).to_h do |choice|
      events = choice.countries.values
      [
        choice.day,
        [
          events.sum { |counts| counts["shown"].to_i },
          events.sum { |counts| counts["granted"].to_i + counts["denied"].to_i }
        ]
      ]
    end
  end

  def median(values)
    sorted = values.sort
    middle = sorted.size / 2
    if sorted.size.odd?
      sorted[middle]
    else
      (sorted[middle - 1] + sorted[middle]) / 2.0
    end
  end
end
