# encoding: UTF-8

# What's out of the ordinary right now, whatever period the dashboard shows,
# so a drop, a spike or a failure is seen the day it happens rather than
# when someone thinks to look.
class Anomalies
  # Weeks of the same weekday a day is judged against, since traffic swings
  # by weekday and a Monday read against a Sunday would always look odd.
  WEEKS_BACK = 4
  # One week back is a single day to judge by, too few to call usual.
  MIN_WEEKS = 2
  SPIKE = 2.0
  DROP = 0.5
  # Below these, a doubling or halving is a handful of views or clicks.
  MIN_VIEWS = 10
  MIN_CLICKS = 20
  SEARCH_DROP = 0.4
  MIN_AI_IMPRESSIONS = 20
  FAILING_RUNS = 2
  MIN_CALLS = 10
  CALL_FAILURE_RATE = 0.2

  Flag = Struct.new(:level, :icon, :title, :detail, :path, keyword_init: true)

  def initialize(today: Date.current)
    @today = today
  end

  def flags
    @flags ||= [views_flag, *search_flags, ai_flag, *consent_flags, *sync_flags, *service_flags, server_errors_flag, link_safety_flag].compact
  end

  def any?
    flags.any?
  end

  private

  def yesterday
    @today - 1
  end

  def views_flag
    stats = BlogStats.new(Period.new(
      {from: (yesterday - WEEKS_BACK * 7).iso8601, to: yesterday.iso8601},
      today: @today
    ))
    daily = stats.daily(:views)
    latest = daily.last
    # A week reaching back into the estimates isn't a usual to judge by.
    weeks = (1..WEEKS_BACK).select do |back|
      yesterday - back * 7 >= BlogStats::VIEWS_SINCE
    end
    return if weeks.size < MIN_WEEKS

    usual = weeks.sum { |back| daily[-1 - back * 7] }.fdiv(weeks.size)
    return if usual < MIN_VIEWS && latest < MIN_VIEWS

    weekday = I18n.l(yesterday, format: "%A")
    if latest >= usual * SPIKE
      Flag.new(
        level: :info,
        icon: "trending-up",
        title: "Views spiked yesterday",
        detail: "#{latest} views against a usual #{usual.round} on a #{weekday}.",
        path: [
          :page_views_path,
          {from: yesterday.iso8601, to: yesterday.iso8601}
        ]
      )
    elsif latest <= usual * DROP
      Flag.new(
        level: :warning,
        icon: "arrow-down",
        title: "Views dropped yesterday",
        detail: "#{latest} views against a usual #{usual.round} on a #{weekday}.",
        path: [
          :page_views_path,
          {from: yesterday.iso8601, to: yesterday.iso8601}
        ]
      )
    end
  end

  # The latest uploaded week against the week before, both whole, since
  # uploads are made by hand and can stop short of yesterday, and a gap in
  # them would otherwise read as a drop.
  def ai_flag
    days = Google::SearchConsole::GenerativeAiSummary.new(Period.new(
      {from: (yesterday - 60).iso8601, to: yesterday.iso8601},
      today: @today
    )).by_date
    return if days.empty?

    latest = days.keys.max
    weeks = [(latest - 6..latest), (latest - 13..latest - 7)]
    return unless weeks.all? { |week| week.all? { |date| days.key?(date) } }

    now, before = weeks.map { |week| week.sum { |date| days[date] } }
    return if now < MIN_AI_IMPRESSIONS && before < MIN_AI_IMPRESSIONS

    detail = "#{now} AI impressions in the week to #{I18n.l(latest)}, against #{before} the week before."
    path = [
      :google_search_console_generative_ai_path,
      {from: (latest - 6).iso8601, to: latest.iso8601}
    ]
    if before.positive? && now >= before * SPIKE
      Flag.new(
        level: :info,
        icon: "sparkles",
        title: "Google AI impressions jumped",
        detail: detail,
        path: path
      )
    elsif now <= before * (1 - SEARCH_DROP)
      Flag.new(
        level: :warning,
        icon: "sparkles",
        title: "Google AI impressions fell",
        detail: detail,
        path: path
      )
    end
  end

  def search_flags
    {
      "Google" => [Google::SearchConsole::Stat, :reports_google_insights_path],
      "Bing" => [Bing::Stat, :reports_bing_insights_path],
      "Yandex" => [Yandex::Stat, :reports_yandex_insights_path]
    }.filter_map { |name, (stat, path)| search_flag(name, stat, path) }
  end

  # The latest synced week, since the engines fill in recent days late
  # and a week cut short would always read as a drop.
  def search_flag(name, stat, path)
    totals = stat.grouped(stat.site_totals.where(:date.gte => yesterday - 60), by: [:date])
      .to_h { |row| [row.date, row.clicks] }
    return if totals.empty?

    latest = totals.keys.max
    now = (latest - 6..latest).sum { |date| totals.fetch(date, 0) }
    before = (latest - 13..latest - 7).sum { |date| totals.fetch(date, 0) }
    return if before < MIN_CLICKS || now > before * (1 - SEARCH_DROP)

    Flag.new(
      level: :warning,
      icon: "search",
      title: "#{name} search clicks fell",
      detail: "#{now} clicks in the week to #{I18n.l(latest)}, down from #{before} the week before.",
      path: [path, {from: (latest - 6).iso8601, to: latest.iso8601}]
    )
  end

  # Yesterday's consent figures against the days before, so a deploy that broke the banner or Mixpanel's
  # tracking is flagged the next morning; none on a figure without enough days to call anything usual.
  def consent_flags
    days = ConsentDays.new([yesterday], today: @today)
    day = days.day(yesterday)
    ConsentDays::RULES.filter_map do |field, rule|
      value, usual = day.public_send(field), days.usual(field, yesterday)
      next unless value && usual && rule.crossed?(value, usual)

      Flag.new(
        level: :warning,
        icon: rule.icon,
        title: rule.title,
        detail: "Yesterday, #{rule.detail.(day, usual)}",
        path: [
          :reports_consent_path,
          {from: yesterday.iso8601, to: yesterday.iso8601}
        ]
      )
    end
  end

  def sync_flags
    SyncRequest::KINDS.values.filter_map do |info|
      finished = SyncRequest.where(kind: info.key, :status.in => %w[succeeded partial failed]).order(finished_at: :desc).limit(FAILING_RUNS).pluck(:status)
      next unless finished.size == FAILING_RUNS && finished.all?("failed")

      Flag.new(
        level: :warning,
        icon: "refresh",
        title: "#{info.section} sync keeps failing",
        detail: "Its last #{FAILING_RUNS} runs failed.",
        path: [:sync_requests_path, {section: info.key}]
      )
    end
  end

  def service_flags
    calls = ExternalCall.where(:created_at.gte => 24.hours.ago).only(:service, :status).to_a
    calls.group_by(&:service).filter_map do |service, of_service|
      failed = of_service.count(&:failed?)
      if of_service.size < MIN_CALLS ||
        failed.fdiv(of_service.size) < CALL_FAILURE_RATE
        next
      end

      Flag.new(
        level: :warning,
        icon: "send",
        title: "#{service} is failing",
        detail: "#{failed} of #{of_service.size} calls failed in the last 24 hours.",
        path: [:reports_api_health_path, {}]
      )
    end
  end

  # Requests to localhost left out, as they aren't the live app's.
  def server_errors_flag
    count = RequestLog.where(:created_at.gte => 24.hours.ago, :status.gte => 500).pluck(:uri).count do |uri|
      !uri.to_s.match?(RequestLog::LOCAL_URI)
    end
    return if count.zero?

    Flag.new(
      level: :warning,
      icon: "alert-triangle",
      title: "Server errors",
      detail: "#{count} #{"request".pluralize(count)} failed with a 5xx status in the last 24 hours.",
      path: [:reports_requests_path, {}]
    )
  end

  def link_safety_flag
    count = Google::SafeBrowsing::LinkCheck.flagged.count
    return if count.zero?

    Flag.new(
      level: :warning,
      icon: "shield-alert",
      title: "Unsafe outbound links",
      detail: "Safe Browsing lists #{count} #{"link".pluralize(count)} readers followed out of the blog.",
      path: [:google_safe_browsing_link_checks_path, {}]
    )
  end
end
