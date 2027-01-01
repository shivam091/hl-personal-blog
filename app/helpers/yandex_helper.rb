# encoding: UTF-8

module YandexHelper
  URL_STATUS_BADGES = {
    "in_search" => "bg-emerald-100 text-emerald-800",
    "excluded" => "bg-red-100 text-red-800",
    "crawled" => "bg-amber-100 text-amber-800",
    "unknown" => "bg-slate-100 text-slate-700"
  }.freeze

  URL_STATUS_CHART_COLORS = {
    "in_search" => ["bg-[#1baf7a]", "#1baf7a"],
    "excluded" => ["bg-[#eb6834]", "#eb6834"],
    "crawled" => ["bg-[#eda100]", "#eda100"],
    "unknown" => ["bg-[#a8a7a1]", "#a8a7a1"]
  }.freeze

  SEVERITY_BADGES = {
    "FATAL" => "bg-red-100 text-red-800",
    "CRITICAL" => "bg-red-100 text-red-800",
    "POSSIBLE_PROBLEM" => "bg-amber-100 text-amber-800",
    "RECOMMENDATION" => "bg-slate-100 text-slate-700"
  }.freeze

  RECRAWL_BADGES = {
    "IN_PROGRESS" => "bg-sky-100 text-sky-800",
    "DONE" => "bg-emerald-100 text-emerald-800",
    "FAILED" => "bg-red-100 text-red-800",
    "REFUSED" => "bg-red-100 text-red-800"
  }.freeze

  RECRAWL_CHART_COLORS = {
    "IN_PROGRESS" => "#2a78d6",
    "DONE" => "#1baf7a",
    "FAILED" => "#eb6834",
    "REFUSED" => "#eda100"
  }.freeze

  HISTORY_BADGES = {
    "IN_PROGRESS" => "bg-sky-100 text-sky-800",
    "SUCCESS" => "bg-emerald-100 text-emerald-800",
    "FAILED" => "bg-red-100 text-red-800"
  }.freeze

  # So no page has to check for itself whether Yandex is ready.
  def yandex_waiting_note(meanwhile = nil)
    site = Yandex::SiteStatus.current
    return unless site&.waiting?

    ["Yandex is still gathering the blog's data, which takes a while after a site is added (last checked #{l(site.checked_at, format: :short)}).",
      meanwhile].compact.join(" ")
  end

  # A search with url: lists only that address, so whether Yandex has the
  # page now shows without signing in to Webmaster.
  def yandex_index_link(url)
    link_to(
      icon("search-check", size: 12),
      "https://yandex.com/search/?#{{text: "url:#{url}"}.to_query}",
      target: "_blank",
      rel: "noopener",
      title: "Check in Yandex search",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS,
      aria: {label: "Check #{url} in Yandex search"}
    )
  end

  # A code with a column of its own would otherwise show twice.
  def yandex_url_status_badge(status, code: true)
    tag.span(class: "#{BingHelper::BADGE_CLASS} #{URL_STATUS_BADGES.fetch(status.state)}") do
      parts = [Yandex::UrlStatus::STATES.fetch(status.state)]
      if code && status.http_status
        parts << tag.span(status.http_status, class: "tabular-nums")
      end
      safe_join(parts, "\n")
    end
  end

  def yandex_recrawl_badge(request)
    tag.span(request.state_label, class: "#{BingHelper::BADGE_CLASS} #{RECRAWL_BADGES.fetch(request.state, "bg-slate-100 text-slate-700")}")
  end

  def yandex_recrawl_chart(history)
    series = history.states.map do |state|
      ChartsHelper::Series.new(
        name: Yandex::RecrawlRequest::STATES.fetch(state, state),
        values: history.counts(state),
        color: RECRAWL_CHART_COLORS.fetch(state, ChartsHelper::SHARE_OTHER_COLOR)
      )
    end
    stacked_chart(
      history.dates,
      series,
      per: history.per,
      x_title: ChartsHelper::DATE_AXIS_TITLES.fetch(history.per),
      y_title: "Requests",
      total_name: "Total",
      label: "Pages Yandex was asked to crawl again per #{history.per}, by what came of each"
    )
  end

  # A code Yandex adds later isn't among the search's choices, so it has
  # nothing to link to.
  def yandex_exclusions_chart(exclusions, filtering = nil, total: exclusions.sum(&:last), keep: [])
    reasons = Yandex::UrlStatus::REASONS
    names = exclusions.to_h do |code, _|
      [code, reasons.fetch(code, code) || "No reason given"]
    end
    ranking_chart(
      kind_rows(exclusions.map do |code, count|
        [names[code], count]
      end),
      total: total,
      x_title: "Pages",
      y_title: "Reason",
      label: "Excluded pages by Yandex's reason",
      links: exclusions.map(&:first).select { |code| reasons.key?(code) }.to_h do |code|
        [names[code], filtering ? list_url(filtering, *keep, state: "excluded", reason: code) : yandex_url_statuses_path(state: "excluded", reason: code)]
      end
    )
  end

  def yandex_history_badge(export)
    tag.span(export.state_label, class: "#{BingHelper::BADGE_CLASS} #{HISTORY_BADGES.fetch(export.state, "bg-slate-100 text-slate-700")}")
  end

  def yandex_crawl_problem_badge(problem)
    color = if (300..399).cover?(problem.http_status)
      "bg-amber-100 text-amber-800"
    else
      "bg-red-100 text-red-800"
    end
    tag.span(problem.http_status || Yandex::HealthDay::CODES[:other_codes], class: "#{BingHelper::BADGE_CLASS} #{color} tabular-nums")
  end

  def yandex_severity_badge(problem)
    tag.span(problem.severity_label, class: "#{BingHelper::BADGE_CLASS} #{SEVERITY_BADGES.fetch(problem.severity, SEVERITY_BADGES["RECOMMENDATION"])}")
  end

  # Said only when there's something to do or to wait for, so a note is always
  # worth reading.
  def yandex_sitemap_notes(sitemap, changed)
    left = sitemap.recrawls_left
    limit = if left&.zero?
      "This month's re-crawls are used up#{"; the next is allowed on #{l(sitemap.recrawl_allowed_on)}" if sitemap.recrawl_allowed_on}."
    elsif left
      "#{pluralize(left, "priority re-crawl")} left this month."
    end
    if sitemap.last_crawled_at.nil?
      ["Yandex hasn't read the blog's sitemap yet, so there's nothing to submit again."]
    elsif sitemap.recrawl_requested_at &&
      sitemap.recrawl_requested_at > sitemap.last_crawled_at
      ["A re-crawl of the sitemap was asked for, and Yandex hasn't read it since."]
    elsif changed.positive?
      [["#{pluralize(changed, "page")} changed or left the sitemap since Yandex last read it.", "Submit it if that shouldn't wait.", limit].compact.join(" ")]
    else
      []
    end
  end

  # The latest day each figure has one, since Yandex's histories don't all
  # end on the same day.
  def yandex_health_tiles(days)
    colors = Yandex::SiteHealthController
    {
      in_search: colors::IN_SEARCH_COLOR,
      excluded_pages: colors::EXCLUDED_COLOR,
      quality_index: colors::QUALITY_COLOR,
      external_links: colors::LINKS_COLOR
    }.map do |field, color|
      day = days.reverse_each.find { |candidate| candidate[field] }
      [Yandex::HealthDay::LABELS.fetch(field.to_s), day&.[](field), color, day ? "On #{l(day.date)}" : "No figure yet"]
    end
  end

  # Pages in search is a count of pages, not of the day's crawling, so it's
  # dashed to read apart from it.
  def yandex_health_measures(days, granularity)
    dates = days.map(&:date)
    counted = {
      whole: true,
      tick: ->(value) { axis_value(value, :count) },
      reading: ->(value) { metric_value(value, :count) }
    }
    [
      ChartsHelper::Measure.new(
        name: "Pages crawled",
        values: granularity.sums(dates, days.map(&:crawled)),
        color: Yandex::SiteHealthController::CRAWLED_COLOR,
        **counted
      ),
      ChartsHelper::Measure.new(
        name: "Pages in search",
        values: granularity.latest(dates, days.map(&:in_search)),
        color: Yandex::SiteHealthController::IN_SEARCH_COLOR,
        dashed: true,
        **counted
      )
    ].select { |measure| measure.values.any? }
  end
end
