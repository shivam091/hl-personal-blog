# encoding: UTF-8

module BingHelper
  BING_WEBMASTER_URL = "https://www.bing.com/webmasters"
  BADGE_CLASS = "rounded-full px-2 py-0.5 text-xs font-medium"
  ERROR_LINE_CLASS = "mt-1 block max-w-xs truncate text-xs text-red-700"
  INDEX_NOW_BADGES = {
    refused: ["Refused", "bg-red-100 text-red-800"], not_sent: ["Not sent", "bg-slate-100 text-slate-700"],
    changed: ["Changed since sent", "bg-amber-100 text-amber-800"], accepted: ["Accepted", "bg-emerald-100 text-emerald-800"],
    removed: ["Removed, not sent", "bg-amber-100 text-amber-800"], removal_sent: ["Removal sent", "bg-slate-100 text-slate-700"]
  }.freeze
  URL_INFO_BADGES = {
    "crawled" => "bg-emerald-100 text-emerald-800", "redirected" => "bg-sky-100 text-sky-800", "failed" => "bg-red-100 text-red-800",
    "not_crawled" => "bg-slate-100 text-slate-700", "refused" => "bg-amber-100 text-amber-800"
  }.freeze
  # Crawled at the base in a cool hue and the troubles in warm ones, so a
  # rise in errors shows as colour as well as height.
  URL_INFO_COLORS = {
    "crawled" => ChartsHelper::SHARE_COLORS[2], "redirected" => ChartsHelper::SHARE_COLORS[0], "failed" => ChartsHelper::SHARE_COLORS[1],
    "refused" => ChartsHelper::SHARE_COLORS[3], "not_crawled" => ChartsHelper::SHARE_OTHER_COLOR
  }.freeze

  # For the site the figures are synced from, so what opens is where they
  # came from.
  def bing_webmaster_url(report, **query)
    site = Bing::ApiClient.site_url
    "#{BING_WEBMASTER_URL}/#{report}?#{{siteUrl: site, **query}.to_query}" if site
  end

  # A search with url: lists only that address, so whether Bing has the page
  # shows without signing in to Webmaster Tools.
  def bing_index_link(url, label:)
    link_to(icon("search-check", size: 12), "https://www.bing.com/search?#{{q: "url:#{url}"}.to_query}",
      target: "_blank", rel: "noopener", title: "Check in Bing's index",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS, aria: {label: label})
  end

  def index_now_badge(state, error)
    label, color = INDEX_NOW_BADGES.fetch(state)
    tag.span(label, class: "#{BADGE_CLASS} #{color}", title: error)
  end

  def url_info_badge(info)
    state = info.state
    tag.span(class: "#{BADGE_CLASS} #{URL_INFO_BADGES.fetch(state)}", title: info.error) do
      safe_join([Bing::UrlInfo::STATES.fetch(state).first, (tag.span(info.http_status, class: "tabular-nums") if info.http_status)].compact, "\n")
    end
  end

  # A state no page was in over the days shown would add a legend entry
  # with nothing in the chart to point at.
  def url_info_state_series(states)
    states.reject { |_state, values| values.all?(&:zero?) }.map do |state, values|
      ChartsHelper::Series.new(name: Bing::UrlInfo::STATES.fetch(state).first, values: values, color: URL_INFO_COLORS.fetch(state))
    end
  end

  # Only what moved since the check before, so a run of unchanged checks
  # reads as quiet and a change stands out.
  def url_info_changes(snapshot, previous)
    return ["First check"] unless previous

    name = ->(state) { Bing::UrlInfo::STATES.fetch(state).first }
    [
      ("#{name.(previous.state)} → #{name.(snapshot.state)}" if snapshot.state != previous.state),
      ("HTTP #{previous.http_status || "—"} → #{snapshot.http_status || "—"}" if snapshot.http_status != previous.http_status && snapshot.state == previous.state),
      ("Crawled again" if snapshot.last_crawled_at && previous.last_crawled_at && snapshot.last_crawled_at > previous.last_crawled_at),
      ("Refused" if snapshot.error.present? && previous.error.blank?),
      ("Answered again" if snapshot.error.blank? && previous.error.present?)
    ].compact
  end

  def bing_error_line(error)
    tag.span(error, class: ERROR_LINE_CLASS, title: error)
  end

  # As a bulk delete list, but the ticked pages are sent to Bing rather than
  # deleted, so nothing asks to confirm.
  def bing_bulk_pages(url, id:, button_icon:, label:, &list)
    tag.div(data: {controller: "bulk-select", bulk_select_one_value: "page", bulk_select_many_value: "pages"}) do
      form = form_with(url: url, method: :post, id: id, class: "mb-3 flex items-center justify-between gap-3", data: {bulk_select_target: "form"}) do
        safe_join([
          tag.p("No pages selected", class: "text-sm text-slate-600", aria: {live: "polite"}, data: {bulk_select_target: "count"}),
          tag.button(type: "submit", disabled: true, data: {bulk_select_target: "submit"},
            class: "#{outline_button_class} disabled:cursor-not-allowed disabled:opacity-50") do
            safe_join([icon(button_icon, size: 14), label], "\n")
          end
        ])
      end
      safe_join([form, capture(&list)])
    end
  end

  def select_page_cell(value, url, form:)
    tag.td(class: "py-2 pr-1 pl-3") do
      tag.input(type: "checkbox", name: "ids[]", value: value, form: form, class: BulkDeleteHelper::ROW_CHECKBOX_CLASS,
        aria: {label: "Select #{url}"}, data: {bulk_select_target: "item", action: "bulk-select#update"})
    end
  end

  def bing_ai_measures(series, cited_pages:)
    counted = {whole: true, tick: ->(value) { axis_value(value, :count) }, reading: ->(value) { metric_value(value, :count) }}
    measures = [ChartsHelper::Measure.new(name: "Citations", values: series[:citations], color: Bing::AiPerformanceController::CITATIONS_COLOR, **counted)]
    measures << ChartsHelper::Measure.new(name: "Cited pages", values: series[:cited_pages], color: Bing::AiPerformanceController::CITED_PAGES_COLOR, dashed: true, **counted) if cited_pages
    measures
  end

  # A boost flag Bing leaves out is shown as unknown rather than "No", which
  # would claim more than Bing said.
  def bing_crawl_setting_rows(setting)
    return [] unless setting

    yes_no = ->(value) { {true => "Yes", false => "No"}[value] }
    rates = setting.crawl_rate.each_with_index.map { |rate, hour| format("%02d:00 %d", hour, rate) }
    [["Synced", l(setting.date)], ["Crawl boost available", yes_no.(setting.crawl_boost_available)],
      ["Crawl boost on", yes_no.(setting.crawl_boost_enabled)], ["Crawl rate by hour", rates.join(" · ").presence]]
  end

  # Indexed pages is a count of pages, not of the day's crawling, so it's
  # dashed to read apart from the two counts of what Bing did.
  def bing_crawl_measures(days)
    counted = {whole: true, tick: ->(value) { axis_value(value, :count) }, reading: ->(value) { metric_value(value, :count) }}
    [
      ChartsHelper::Measure.new(name: "Crawl requests", values: days.map(&:crawled_pages), color: Bing::CrawlController::CRAWLED_COLOR, **counted),
      ChartsHelper::Measure.new(name: "Crawl errors", values: days.map(&:crawl_errors), color: Bing::CrawlController::ERRORS_COLOR, **counted),
      ChartsHelper::Measure.new(name: "Indexed pages", values: days.map(&:in_index), color: Bing::CrawlController::INDEXED_COLOR, dashed: true, **counted)
    ]
  end

  # The pages either counted most, so a page with clicks but no visits, or
  # the reverse, shows where the two part.
  def bing_visit_paths(pages, landed)
    (pages.keys | landed.keys).compact.sort_by { |path| [-[pages[path]&.clicks.to_i, landed.fetch(path, 0)].max, path] }.first(10)
  end
end
