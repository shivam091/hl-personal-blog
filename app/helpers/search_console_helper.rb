# encoding: UTF-8

module SearchConsoleHelper
  VERDICT_BADGE_CLASSES = {
    "PASS" => "bg-emerald-100 text-emerald-800",
    "PARTIAL" => "bg-amber-100 text-amber-800",
    "FAIL" => "bg-red-100 text-red-800",
    "NEUTRAL" => "bg-slate-100 text-slate-700"
  }.freeze
  VERDICT_LABELS = {
    "PASS" => "Indexed",
    "PARTIAL" => "Partial",
    "FAIL" => "Error",
    "NEUTRAL" => "Excluded"
  }.freeze
  VERDICT_CHART_COLORS = {
    "PASS" => ["bg-[#1baf7a]", "#1baf7a"],
    "PARTIAL" => ["bg-[#eda100]", "#eda100"],
    "FAIL" => ["bg-[#eb6834]", "#eb6834"],
    "NEUTRAL" => ["bg-[#a8a7a1]", "#a8a7a1"]
  }.freeze

  SEARCH_CONSOLE_URL = "https://search.google.com/search-console"

  # For the property the figures are synced from, so what opens is where
  # they came from.
  def search_console_url(report, **query)
    site = Rails.application.credentials.dig(:google, :search_console_site).presence
    "#{SEARCH_CONSOLE_URL}/#{report}?#{{resource_id: site, **query}.to_query}" if site
  end

  def search_console_generative_ai_url(search_type)
    view = if search_type.to_s.start_with?("Discover")
      "discover"
    else
      "search-analytics"
    end
    search_console_url("performance/#{view}/ai")
  end

  # A page's inspection says why it is or isn't indexed; one never
  # inspected is listed for inspecting on URL inspection.
  def sitemap_page_target(page)
    inspection = page.url_inspection
    if inspection
      google_search_console_url_inspection_path(inspection)
    else
      google_search_console_url_inspections_path(anchor: "not-inspected")
    end
  end

  def verdict_chart_color(verdict)
    VERDICT_CHART_COLORS.fetch(verdict, [ChartsHelper::SHARE_OTHER_SWATCH, ChartsHelper::SHARE_OTHER_COLOR])
  end

  def verdict_label(verdict)
    VERDICT_LABELS.fetch(verdict, verdict.presence || "—")
  end

  def verdict_badge(verdict)
    tag.span(
      verdict_label(verdict),
      class: ["rounded-full px-2 py-0.5 text-xs font-medium whitespace-nowrap", VERDICT_BADGE_CLASSES.fetch(verdict, "bg-slate-100 text-slate-600")]
    )
  end

  def humanize_state(state)
    state.present? ? state.to_s.downcase.humanize : "—"
  end

  def url_inspection_rows(inspection)
    [
      ["Verdict", verdict_badge(inspection.verdict)],
      ["Coverage", inspection.coverage_state],
      ["Indexing allowed", humanize_state(inspection.indexing_state)],
      ["Robots.txt", humanize_state(inspection.robots_txt_state)],
      ["Page fetch", humanize_state(inspection.page_fetch_state)],
      ["Crawled as", humanize_state(inspection.crawled_as)],
      ["Last crawled", time_or_dash(inspection.last_crawled_at)],
      ["First indexed", indexed_detail(inspection)],
      *([["Reindexed", time_or_dash(inspection.reindexed_at)]] if inspection.reindexed_at),
      ["Inspected", time_or_dash(inspection.inspected_at)]
    ]
  end

  # Shown with the check before it, since Google doesn't say when it got in.
  def indexed_detail(inspection)
    return time_or_dash(nil) unless inspection.first_indexed_at

    detail = if inspection.indexed_after
      safe_join([" (not indexed at ", time_tag(inspection.indexed_after), ")"])
    else
      " (indexed when first inspected)"
    end
    safe_join([time_tag(inspection.first_indexed_at), tag.span(detail, class: "text-slate-500")])
  end

  def url_inspection_canonical_rows(inspection)
    [
      ["Declared canonical", inspection.user_canonical],
      ["Google's canonical", inspection.google_canonical],
      ["Match", inspection.canonical_mismatch? ? tag.span("Google chose a different URL", class: "font-medium text-amber-700") : "Yes"]
    ]
  end

  # Sitemaps go in a group of their own, so they read apart from the fixed picks.
  def page_indexing_options(indexing)
    options = options_for_select(Google::SearchConsole::PageIndexing::PAGES.invert.to_a, indexing.pages)
    sitemaps = indexing.sitemaps.map do |url|
      [IndexCoverage.path_of(url) || url, url]
    end
    if sitemaps.any?
      options + tag.optgroup(options_for_select(sitemaps, indexing.pages), label: "Filter to sitemaps")
    else
      options
    end
  end
end
