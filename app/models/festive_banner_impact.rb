# encoding: UTF-8

# Whether the festive banner costs readers anything, from the days it was up
# set against the period's other days. Mixpanel never hears whether a reader
# saw the banner, and asking would tie the banner to readers who declined
# analytics, so whole days are compared rather than sessions. A festival day
# differs in more than its banner (who visits, and why), so a gap says the
# two kinds of day differ, not that the banner made them.
class FestiveBannerImpact
  # Fewer sessions than this on either side and a rate is mostly noise.
  MIN_SESSIONS = Mixpanel::Report::MIN_VIEWS
  # Read at its 75th percentile as Google reads it, which a handful of
  # readings can't place.
  MIN_CLS_READINGS = 20

  # Holds counts rather than finished rates, so a figure can be left out when
  # its own count is too small to trust.
  Side = Struct.new(:days, :sessions, :cls, keyword_init: true) do
    def enough_sessions? = sessions.sessions >= MIN_SESSIONS
    def enough_cls? = cls.count >= MIN_CLS_READINGS

    def bounce_rate = (sessions.bounce_rate if enough_sessions?)
    def pages_per_session = (sessions.pages_per_session if enough_sessions?)
    def cls_p75 = (cls.p75 if enough_cls?)
    def cls_good_share = (cls.share("good") if enough_cls?)
  end

  attr_reader :period

  def initialize(period, report: Mixpanel::Report.new(period))
    @period = period
    @report = report
  end

  def banner_days
    @banner_days ||= side(shown_dates & synced_dates)
  end

  def other_days
    @other_days ||= side(synced_dates - shown_dates)
  end

  # Both kinds of day are needed, or there's nothing to set either against.
  def any?
    banner_days.days.positive? && other_days.days.positive?
  end

  private

  attr_reader :report

  # Only days Mixpanel has synced, so a day not yet imported doesn't read as
  # one nobody visited.
  def synced_dates
    @synced_dates ||= report.days_synced
  end

  # Over every country: Mixpanel's figures here aren't split by one, so a
  # day is a banner day wherever the banner was up.
  def shown_dates
    @shown_dates ||= FestiveBannerDay.within(period).select do |day|
      day.occasions.values.any? do |splits|
        splits.fetch("countries", {}).values.any? do |events|
          events["shown"].to_i.positive?
        end
      end
    end.to_set { |day| Date.iso8601(day.day) }
  end

  def side(dates)
    Side.new(
      days: dates.size,
      sessions: report.total { |session| dates.include?(session.date) },
      cls: report.vitals(dates: dates).find { |vital| vital.metric == "CLS" }
    )
  end
end
