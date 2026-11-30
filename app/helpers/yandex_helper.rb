# encoding: UTF-8

module YandexHelper
  URL_STATUS_BADGES = {
    "in_search" => "bg-emerald-100 text-emerald-800", "excluded" => "bg-red-100 text-red-800",
    "crawled" => "bg-amber-100 text-amber-800", "unknown" => "bg-slate-100 text-slate-700"
  }.freeze

  SEVERITY_BADGES = {
    "FATAL" => "bg-red-100 text-red-800", "CRITICAL" => "bg-red-100 text-red-800",
    "POSSIBLE_PROBLEM" => "bg-amber-100 text-amber-800", "RECOMMENDATION" => "bg-slate-100 text-slate-700"
  }.freeze

  RECRAWL_BADGES = {
    "IN_PROGRESS" => "bg-sky-100 text-sky-800", "DONE" => "bg-emerald-100 text-emerald-800",
    "FAILED" => "bg-red-100 text-red-800", "REFUSED" => "bg-red-100 text-red-800"
  }.freeze

  # A search with url: lists only that address, so whether Yandex has the
  # page now shows without signing in to Webmaster.
  def yandex_index_link(url)
    link_to(icon("search-check", size: 12), "https://yandex.com/search/?#{{text: "url:#{url}"}.to_query}",
      target: "_blank", rel: "noopener", title: "Check in Yandex search",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS, aria: {label: "Check #{url} in Yandex search"})
  end

  # A code with a column of its own would otherwise show twice.
  def yandex_url_status_badge(status, code: true)
    tag.span(class: "#{BingHelper::BADGE_CLASS} #{URL_STATUS_BADGES.fetch(status.state)}") do
      safe_join([Yandex::UrlStatus::STATES.fetch(status.state), (tag.span(status.http_status, class: "tabular-nums") if code && status.http_status)].compact, "\n")
    end
  end

  def yandex_recrawl_badge(request)
    tag.span(request.state_label, class: "#{BingHelper::BADGE_CLASS} #{RECRAWL_BADGES.fetch(request.state, "bg-slate-100 text-slate-700")}")
  end

  def yandex_crawl_problem_badge(problem)
    color = (300..399).cover?(problem.http_status) ? "bg-amber-100 text-amber-800" : "bg-red-100 text-red-800"
    tag.span(problem.http_status || Yandex::HealthDay::CODES[:other_codes], class: "#{BingHelper::BADGE_CLASS} #{color} tabular-nums")
  end

  def yandex_severity_badge(problem)
    tag.span(problem.severity_label, class: "#{BingHelper::BADGE_CLASS} #{SEVERITY_BADGES.fetch(problem.severity, SEVERITY_BADGES["RECOMMENDATION"])}")
  end

  # What to do about the blog's own sitemap, said only when there's
  # something to do or to wait for.
  def yandex_sitemap_notes(sitemap, changed)
    left = sitemap.recrawls_left
    limit = if left&.zero?
      "This month's re-crawls are used up#{"; the next is allowed on #{l(sitemap.recrawl_allowed_on)}" if sitemap.recrawl_allowed_on}."
    elsif left
      "#{pluralize(left, "priority re-crawl")} left this month."
    end
    if sitemap.last_crawled_at.nil?
      ["Yandex hasn't read the blog's sitemap yet, so there's nothing to submit again."]
    elsif sitemap.recrawl_requested_at && sitemap.recrawl_requested_at > sitemap.last_crawled_at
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
    {in_search: colors::IN_SEARCH_COLOR, excluded_pages: colors::EXCLUDED_COLOR, quality_index: colors::QUALITY_COLOR,
     external_links: colors::LINKS_COLOR}.map do |field, color|
      day = days.reverse_each.find { |candidate| candidate[field] }
      [Yandex::HealthDay::LABELS.fetch(field.to_s), day&.[](field), color, day ? "On #{l(day.date)}" : "No figure yet"]
    end
  end

  # Pages in search is a count of pages, not of the day's crawling, so it's
  # dashed to read apart from it.
  def yandex_health_measures(days)
    counted = {whole: true, tick: ->(value) { axis_value(value, :count) }, reading: ->(value) { metric_value(value, :count) }}
    [
      ChartsHelper::Measure.new(name: "Pages crawled", values: days.map(&:crawled), color: Yandex::SiteHealthController::CRAWLED_COLOR, **counted),
      ChartsHelper::Measure.new(name: "Pages in search", values: days.map(&:in_search), color: Yandex::SiteHealthController::IN_SEARCH_COLOR, dashed: true, **counted)
    ].select { |measure| measure.values.any? }
  end
end
