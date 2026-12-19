# encoding: UTF-8

module BingHelper
  BING_WEBMASTER_URL = "https://www.bing.com/webmasters"
  BADGE_CLASS = "rounded-full px-2 py-0.5 text-xs font-medium"
  ERROR_LINE_CLASS = "mt-1 block max-w-xs truncate text-xs text-red-700"
  INDEX_NOW_BADGES = {
    refused: ["Refused", "bg-red-100 text-red-800"],
    not_sent: ["Not sent", "bg-slate-100 text-slate-700"],
    changed: ["Changed since sent", "bg-amber-100 text-amber-800"],
    accepted: ["Accepted", "bg-emerald-100 text-emerald-800"],
    removed: ["Removed, not sent", "bg-amber-100 text-amber-800"],
    removal_sent: ["Removal sent", "bg-slate-100 text-slate-700"]
  }.freeze
  URL_INFO_BADGES = {
    "crawled" => "bg-emerald-100 text-emerald-800",
    "redirected" => "bg-sky-100 text-sky-800",
    "failed" => "bg-red-100 text-red-800",
    "not_crawled" => "bg-amber-100 text-amber-800",
    "refused" => "bg-slate-100 text-slate-700"
  }.freeze
  URL_INFO_CHART_COLORS = {
    "crawled" => ["bg-[#1baf7a]", "#1baf7a"],
    "redirected" => ["bg-[#2a78d6]", "#2a78d6"],
    "failed" => ["bg-[#eb6834]", "#eb6834"],
    "not_crawled" => ["bg-[#eda100]", "#eda100"],
    "refused" => ["bg-[#a8a7a1]", "#a8a7a1"]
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
    link_to(
      icon("search-check", size: 12),
      "https://www.bing.com/search?#{{q: "url:#{url}"}.to_query}",
      target: "_blank",
      rel: "noopener",
      title: "Check in Bing's index",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS,
      aria: {label: label}
    )
  end

  # Bing leaves most searches without a country, so its small figures beside
  # each would otherwise look like a mistake.
  def bing_countries_note(countries)
    unplaced = Bing::BreakdownTotal::OTHER_COUNTRIES
    "#{bing_upload_note(countries)} It puts #{pluralize(number_with_delimiter(countries.clicks(unplaced)), "click")} and " \
      "#{pluralize(number_with_delimiter(countries.impressions(unplaced)), "impression")} under no country."
  end

  def bing_upload_note(upload)
    "Bing's totals from the file dated #{l(upload.day)}, over the range it was exported for, whatever period is picked."
  end

  def bing_country_label(code)
    if code == Bing::BreakdownTotal::OTHER_COUNTRIES
      "Other countries"
    else
      country_label(code)
    end
  end

  # There are more queries than the charts' usual five colours, and shapes
  # alone would repeat.
  def query_day_series(figures)
    figures.zip(ChartsHelper::WIDE_SHARE_COLORS, ChartsHelper::ROW_MARKERS.cycle).map do |(query, values), color, marker|
      ChartsHelper::Series.new(
        name: query,
        values: values,
        color: color,
        marker: marker
      )
    end
  end

  def index_now_badge(state, error)
    label, color = INDEX_NOW_BADGES.fetch(state)
    tag.span(label, class: "#{BADGE_CLASS} #{color}", title: error)
  end

  def url_info_badge(info)
    state = info.state
    tag.span(class: "#{BADGE_CLASS} #{URL_INFO_BADGES.fetch(state)}", title: info.error) do
      parts = [Bing::UrlInfo::STATES.fetch(state).first]
      if info.http_status
        parts << tag.span(info.http_status, class: "tabular-nums")
      end
      safe_join(parts, "\n")
    end
  end

  def bing_error_line(error)
    tag.span(error, class: ERROR_LINE_CLASS, title: error)
  end

  # As a bulk delete list, but the ticked pages are sent to Bing rather than
  # deleted, so nothing asks to confirm.
  def bing_bulk_pages(url, id:, button_icon:, label:, &list)
    tag.div(data: {
      controller: "bulk-select",
      bulk_select_one_value: "page",
      bulk_select_many_value: "pages"
    }) do
      form = form_with(url: url, method: :post, id: id, class: "mb-3 flex items-center justify-between gap-3", data: {bulk_select_target: "form"}) do
        safe_join([
          tag.p("No pages selected", class: "text-sm text-slate-600", aria: {live: "polite"}, data: {bulk_select_target: "count"}),
          tag.button(
            type: "submit",
            disabled: true,
            data: {bulk_select_target: "submit"},
            class: "#{outline_button_class} disabled:cursor-not-allowed disabled:opacity-50"
          ) do
            safe_join([icon(button_icon, size: 14), label], "\n")
          end
        ])
      end
      safe_join([form, capture(&list)])
    end
  end

  def select_page_cell(value, url, form:)
    tag.td(class: "py-2 pr-1 pl-3") do
      tag.input(
        type: "checkbox",
        name: "ids[]",
        value: value,
        form: form,
        class: BulkDeleteHelper::ROW_CHECKBOX_CLASS,
        aria: {label: "Select #{url}"},
        data: {
          bulk_select_target: "item",
          action: "bulk-select#update"
        }
      )
    end
  end

  def bing_ai_measures(series, dates, granularity, cited_pages:)
    counted = {
      whole: true,
      tick: ->(value) { axis_value(value, :count) },
      reading: ->(value) { metric_value(value, :count) }
    }
    measures = [
      ChartsHelper::Measure.new(
        name: "Citations",
        values: granularity.sums(dates, series[:citations]),
        color: Bing::AiPerformanceController::CITATIONS_COLOR,
        **counted
      )
    ]
    # Averaged, since a page cited on several days would be added up once for each.
    if cited_pages
      measures << ChartsHelper::Measure.new(
        name: granularity.by == "day" ? "Cited pages" : "Cited pages a day",
        values: granularity.averages(dates, series[:cited_pages]),
        color: Bing::AiPerformanceController::CITED_PAGES_COLOR,
        dashed: true,
        **counted,
        reading: ->(value) {
          number_with_precision(value, precision: 1, strip_insignificant_zeros: true)
        }
      )
    end
    measures
  end

  # A boost flag Bing leaves out is shown as unknown rather than "No", which
  # would claim more than Bing said.
  def bing_crawl_setting_rows(setting)
    return [] unless setting

    yes_no = ->(value) { {true => "Yes", false => "No"}[value] }
    rates = setting.crawl_rate.each_with_index.map do |rate, hour|
      format("%02d:00\u00A0%d", hour, rate)
    end
    [["Synced", l(setting.date)], ["Crawl boost available", yes_no.(setting.crawl_boost_available)],
      ["Crawl boost on", yes_no.(setting.crawl_boost_enabled)], ["Crawl rate by hour", rates.join(" · ").presence]]
  end

  # Indexed pages is a count of pages, not of the day's crawling, so it's
  # dashed to read apart from the two counts of what Bing did.
  def bing_crawl_measures(days, granularity)
    dates = days.map(&:date)
    counted = {
      whole: true,
      tick: ->(value) { axis_value(value, :count) },
      reading: ->(value) { metric_value(value, :count) }
    }
    [
      ChartsHelper::Measure.new(
        name: "Crawl requests",
        values: granularity.sums(dates, days.map(&:crawled_pages)),
        color: Bing::CrawlController::CRAWLED_COLOR,
        **counted
      ),
      ChartsHelper::Measure.new(
        name: "Crawl errors",
        values: granularity.sums(dates, days.map(&:crawl_errors)),
        color: Bing::CrawlController::ERRORS_COLOR,
        **counted
      ),
      ChartsHelper::Measure.new(
        name: "Indexed pages",
        values: granularity.latest(dates, days.map(&:in_index)),
        color: Bing::CrawlController::INDEXED_COLOR,
        dashed: true,
        **counted
      )
    ]
  end
end
