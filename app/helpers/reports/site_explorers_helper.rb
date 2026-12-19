# encoding: UTF-8

module Reports
  module SiteExplorersHelper
    # Each status in the colour of the Search Console verdict it comes from,
    # so it reads the same as on URL inspection.
    STATUS_VERDICTS = {
      "indexed" => "PASS",
      "warning" => "PARTIAL",
      "error" => "FAIL",
      "excluded" => "NEUTRAL",
      "unchecked" => nil
    }.freeze
    BING_STATE_CLASSES = {
      "crawled" => "bg-emerald-100 text-emerald-800",
      "not_crawled" => "bg-amber-100 text-amber-800",
      "redirected" => "bg-sky-100 text-sky-800",
      "failed" => "bg-red-100 text-red-800",
      "refused" => "bg-slate-100 text-slate-700",
      "unchecked" => "bg-white text-slate-500 ring-1 ring-slate-200"
    }.freeze
    # Keyed off the item's own aria-expanded, not an ancestor's, so a shut
    # folder inside an open one keeps its own chevron and icon.
    TREE_ITEM_CLASS = "outline-none [&:focus-visible>div]:ring-2 [&:focus-visible>div]:ring-sky-500 " \
      "[&[aria-expanded=true]>div_[data-chevron]]:rotate-90 [&[aria-expanded=true]>div_[data-shut]]:hidden " \
      "[&[aria-expanded=false]>div_[data-open]]:hidden"
    TREE_ROW_CLASS = "group/row flex items-center gap-1 rounded-md py-px pr-2 pl-1 text-sm"
    TREE_LINK_CLASS = "flex min-w-0 flex-1 items-center gap-1.5 py-1 pl-0.5 outline-none"
    # Each status in the colour its chart bar is drawn in, so a page's dot in
    # the tree reads as the same status as the folder's chart.
    STATUS_DOT_CLASSES = {
      "indexed" => "bg-[#1baf7a]",
      "warning" => "bg-[#eda100]",
      "error" => "bg-[#eb6834]",
      "excluded" => "bg-[#a8a7a1]",
      "unchecked" => "bg-white ring-1 ring-slate-300"
    }.freeze

    def site_explorer_status_rows(folder)
      folder.statuses.map do |status, count|
        swatch, color = verdict_chart_color(STATUS_VERDICTS.fetch(status))
        [SiteExplorer::STATUSES.fetch(status), count, swatch, color]
      end
    end

    def site_explorer_status_badge(status)
      tag.span(
        SiteExplorer::STATUSES.fetch(status),
        class: ["rounded-full px-2 py-0.5 text-xs font-medium whitespace-nowrap",
          SearchConsoleHelper::VERDICT_BADGE_CLASSES.fetch(STATUS_VERDICTS.fetch(status), "bg-slate-100 text-slate-600")]
      )
    end

    def site_explorer_bing_badge(page)
      tag.span(
        SiteExplorer::BING_STATES.fetch(page.bing_state),
        title: page.bing&.error,
        class: ["rounded-full px-2 py-0.5 text-xs font-medium whitespace-nowrap", BING_STATE_CLASSES.fetch(page.bing_state)]
      )
    end

    def site_explorer_yandex_badge(page)
      return yandex_url_status_badge(page.yandex) if page.yandex

      tag.span(
        SiteExplorer::YANDEX_STATES.fetch("unchecked"),
        class: ["rounded-full px-2 py-0.5 text-xs font-medium whitespace-nowrap", BING_STATE_CLASSES.fetch("unchecked")]
      )
    end

    def site_explorer_status_dot(page)
      tag.span(
        class: ["size-2 shrink-0 rounded-full", STATUS_DOT_CLASSES.fetch(page.status)],
        title: "Google: #{SiteExplorer::STATUSES.fetch(page.status)} · Bing: #{SiteExplorer::BING_STATES.fetch(page.bing_state)} · " \
          "Yandex: #{SiteExplorer::YANDEX_STATES.fetch(page.yandex_state)}"
      )
    end

    # How much of the folder Google has, so a section falling out of the index
    # shows in the tree before it's opened.
    def site_explorer_health_bar(folder)
      total = folder.all_pages.size
      tag.div(
        meter(folder.indexed, total, label: "Pages of #{folder.root? ? "the site" : folder.path} indexed by Google", size: "h-1.5"),
        class: "hidden w-10 shrink-0 sm:block",
        title: "#{number_with_delimiter(folder.indexed)} of #{number_with_delimiter(total)} indexed by Google"
      )
    end

    def site_explorer_page_url(page)
      site_explorer_url(folder: page.folder_path.presence, path: page.path)
    end

    # The list goes back to its first page in another folder or filter, as
    # what was on page three there means nothing here.
    def site_explorer_url(**overrides)
      list_url(@period, @sorting, @kept, **overrides)
    end

    def site_explorer_folder_url(folder)
      site_explorer_url(folder: folder.path.presence)
    end

    def site_explorer_folder_label(folder)
      folder.root? ? Blog.host : folder.name
    end

    def site_explorer_page_rows(page)
      inspection = page.inspection
      info = page.bing
      google_status = [site_explorer_status_badge(page.status)]
      if inspection&.coverage_state.present?
        google_status << " #{inspection.coverage_state}"
      end
      yandex_status = [site_explorer_yandex_badge(page)]
      yandex_status << " #{page.yandex.reason}" if page.yandex&.reason
      [
        ["Google", safe_join(google_status)],
        ["Google last crawled", time_or_dash(page.google_crawled_at)],
        *([["Google's canonical", inspection.google_canonical]] if inspection&.canonical_mismatch?),
        ["Robots.txt", humanize_state(inspection&.robots_txt_state)],
        ["Indexing allowed", humanize_state(inspection&.indexing_state)],
        ["Bing", site_explorer_bing_badge(page)],
        ["Bing HTTP code", info&.http_status || "—"],
        ["Bing last crawled", time_or_dash(page.bing_crawled_at)],
        ["Bing discovered", time_or_dash(info&.discovered_at)],
        ["Document size", info&.document_size ? number_to_human_size(info.document_size) : "—"],
        ["Anchors", info&.anchor_count ? number_with_delimiter(info.anchor_count) : "—"],
        ["Yandex", safe_join(yandex_status)],
        ["Yandex last crawled", time_or_dash(page.yandex_crawled_at)],
        ["Last changed", time_or_dash(page.sitemap_page.last_modified_at)],
        ["Google clicks", number_with_delimiter(page.google_clicks)],
        ["Google impressions", number_with_delimiter(page.google_impressions)],
        ["Google CTR", site_explorer_figure(page, "google_ctr")],
        ["Google position", site_explorer_figure(page, "google_position")],
        ["Bing clicks", number_with_delimiter(page.bing_clicks)],
        ["Bing impressions", number_with_delimiter(page.bing_impressions)],
        ["Bing CTR", site_explorer_figure(page, "bing_ctr")],
        ["Bing position", site_explorer_figure(page, "bing_position")],
        ["Yandex clicks", number_with_delimiter(page.yandex_clicks)],
        ["Yandex impressions", number_with_delimiter(page.yandex_impressions)],
        ["Yandex CTR", site_explorer_figure(page, "yandex_ctr")],
        ["Yandex position", site_explorer_figure(page, "yandex_position")],
        *site_explorer_ai_rows(page)
      ]
    end

    def site_explorer_ai_rows(row)
      @explorer.ai_pages.columns.map do |column|
        label = tag.span(column.label, title: column.note)
        [label, site_explorer_count(row.public_send(column.key))]
      end
    end

    # Dashed where nothing uploaded says, which isn't the same as none.
    def site_explorer_count(count)
      count ? number_with_delimiter(count) : "—"
    end

    def site_explorer_figure(row, column)
      metric_value(row.public_send(column), column.end_with?("_ctr") ? :percent : :position)
    end
  end
end
