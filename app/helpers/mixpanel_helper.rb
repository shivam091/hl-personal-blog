# encoding: UTF-8

module MixpanelHelper
  # In the order a reader moves through the section, so the tabs read as a tour.
  TABS = {
    "Overview" => :mixpanel_overview_path,
    "Explore" => :mixpanel_explore_path,
    "Sessions" => :mixpanel_sessions_path,
    "Visitors" => :mixpanel_visitors_path,
    "Pages" => :mixpanel_pages_path,
    "Acquisition" => :mixpanel_acquisition_path,
    "Conversions" => :mixpanel_conversions_path,
    "Retention" => :mixpanel_retention_path,
    "Interactions" => :mixpanel_interactions_path,
    "Search" => :mixpanel_search_path,
    "Web Vitals" => :mixpanel_web_vitals_path,
    "Issues" => :mixpanel_issues_path,
    "Events" => :mixpanel_events_path
  }.freeze
  # By what an event is, so a session's timeline can be scanned by colour.
  EVENT_TONES = {
    "page_viewed" => "bg-sky-50 text-sky-800 ring-sky-200",
    "page_leave" => "bg-slate-50 text-slate-600 ring-slate-200",
    "session_started" => "bg-indigo-50 text-indigo-800 ring-indigo-200",
    "$mp_rage_click" => "bg-red-50 text-red-800 ring-red-200",
    "$mp_dead_click" => "bg-amber-50 text-amber-800 ring-amber-200",
    "js_error" => "bg-red-50 text-red-800 ring-red-200"
  }.freeze
  GOAL_TONE = "bg-emerald-50 text-emerald-800 ring-emerald-200"
  VITAL_TONE = "bg-violet-50 text-violet-800 ring-violet-200"
  OTHER_TONE = "bg-white text-slate-700 ring-slate-200"

  # Scrolled sideways rather than wrapped, as Search Console's breakdowns are, since the section is one link in the
  # menu and these are how its pages are reached. The tab open is named in the breadcrumbs, ahead of anything the
  # page adds, as the menu no longer names it.
  def mixpanel_tabs(period = @period)
    current_label = mixpanel_current_tab
    if current_label && current_label != TABS.keys.first
      route = TABS.fetch(current_label)
      # Linked unless the tab is open unfiltered, as from a record's page, a search or a filter tab it leads back to the whole list.
      filtered = request.query_parameters.except(*period.query.keys.map(&:to_s), "page").any?
      linked = !current_page?(public_send(route)) || filtered
      page_breadcrumbs.unshift([current_label, (public_send(route, **period.query) if linked)])
    end

    tag.nav(class: "mb-6 flex gap-1 overflow-x-auto border-b border-slate-200 text-sm [scrollbar-width:none]", aria: {label: "Mixpanel reports"}) do
      safe_join(TABS.map do |label, route|
        current = label == current_label
        link_to label, public_send(route, **period.query), aria: {current: (current ? "page" : nil)},
          class: ["-mb-px border-b-2 px-3 py-2 whitespace-nowrap",
            current ? "border-slate-900 font-medium text-slate-900" : "border-transparent text-slate-600 hover:border-slate-300 hover:text-slate-900"]
      end)
    end
  end

  # Each table and chart's CSV for the header's Export menu, as [label, url, description].
  def mixpanel_exports
    page = controller_name == "reports" ? action_name : (controller_name if action_name == "index")
    exports = Mixpanel::Exports::Base.for(page) if page
    return [] unless exports

    exports::TABLES.map { |key, (label, description)| [label, mixpanel_export_url(key), description] }
  end

  # With the page's period, search and sort, so a CSV holds what the page lists.
  def mixpanel_export_url(key)
    list_url(@period, @filtering, @sorting, format: :csv, export: key)
  end

  # A session's, visitor's or event's own page belongs to the list it's opened from.
  def mixpanel_current_tab
    TABS.find { |label, route| current_page?(public_send(route)) }&.first ||
      {"sessions" => "Sessions", "visitors" => "Visitors", "events" => "Events", "explore" => "Explore"}[controller_name]
  end

  # A figure with its change from the period compared with stacked under it, as on the list pages. The change is
  # left out without an earlier period holding data, so a first period doesn't read as everything new.
  def mixpanel_figure(shown, current, previous, measure, compared:)
    safe_join([shown, (row_change(current, previous, measure) if compared)].compact)
  end

  # A table's Total row, for report_table's total. Cells follow the label, one per column: nil for a column with no
  # total, or [shown, current, previous, measure], previous being the period compared with's total.
  # A list's total (numbered: true) leaves its row number cell empty and is
  # spaced as the rows are, so its figures line up with theirs.
  # So Total stays over a list's name column wherever its layout moves it.
  def mixpanel_total_row(cells, compared:, label: "Total", numbered: false, row_numbers: numbered)
    space = numbered ? "py-2" : "py-1.5"
    cells = [:label, *cells] unless cells.include?(:label)
    tag.tr(class: "bg-white text-slate-900") do
      safe_join([(tag.td if row_numbers), *cells.map do |cell|
        next tag.th(label, scope: "row", class: "px-3 #{space} text-left font-semibold") if cell == :label
        next tag.td if cell.nil?

        shown, current, previous, measure = cell
        tag.td(mixpanel_figure(tag.span(shown, class: "font-semibold"), current, previous, measure, compared: compared),
          class: numbered ? "px-3 py-2 text-right whitespace-nowrap tabular-nums" : cell_class)
      end].compact)
    end
  end

  # From the layout, so the headings follow its order, hidden columns and row numbers.
  def mixpanel_layout_heads(layout, sorting, keep:, titles: {})
    heads = layout.visible_columns.map do |column|
      [column.label, (column.key if column.sortable?), (:right if column.align == "right"), titles[column.key]]
    end
    mixpanel_list_heads(sorting, heads, keep: keep, row_numbers: layout.row_numbers?)
  end

  # Keyed by column, so a hidden column's total leaves with it.
  def mixpanel_layout_total_row(layout, cells, **options)
    mixpanel_total_row(cells.values_at(*layout.visible_keys), numbered: true, row_numbers: layout.row_numbers?, **options)
  end

  # As the other lists head theirs, so a column sorts from its heading.
  def mixpanel_list_heads(sorting, heads, keep:, row_numbers: true)
    numbered = tag.th("#", scope: "col", class: list_heading_right_class, aria: {label: "Row number"}) if row_numbers
    safe_join([numbered, *heads.map do |label, column, align, title|
      classes = "px-3 py-2.5 font-semibold whitespace-nowrap #{"text-right" if align == :right}"
      column ? sort_header(sorting, label, column, keep: keep, class: classes, title: title) : tag.th(label, scope: "col", class: classes, title: title)
    end])
  end

  def mixpanel_event_badge(name)
    tone = EVENT_TONES[name] ||
      (VITAL_TONE if Mixpanel::Event::WEB_VITALS.include?(name)) ||
      (GOAL_TONE if Mixpanel::Session::CONVERSIONS.values.any? { |_, names| Array(names).include?(name) }) || OTHER_TONE
    link_to name, mixpanel_event_path(name, **(@period&.query || {})), class: "inline-flex rounded px-1.5 py-0.5 font-mono text-xs ring-1 ring-inset #{tone} hover:underline"
  end

  def mixpanel_conversion_badges(keys)
    safe_join(Array(keys).map do |key|
      label = Mixpanel::Session::CONVERSIONS.dig(key, 0) || key
      tag.span(key.humanize, title: label, class: "inline-flex rounded px-1.5 py-0.5 text-xs ring-1 ring-inset #{Mixpanel::Session::GOALS.include?(key) ? GOAL_TONE : OTHER_TONE}")
    end, " ")
  end

  def mixpanel_replay_link(replay_id, distinct_id: nil, time: nil, label: "Replay")
    url = mixpanel_client.replay_url(replay_id, distinct_id: distinct_id, time: time)
    return unless url

    link_to url, target: "_blank", rel: "noopener", title: "Watch in Mixpanel",
      class: "#{export_class} whitespace-nowrap" do
      safe_join([icon("play", size: 12), label])
    end
  end

  def mixpanel_replay_links(replays)
    links = Array(replays).each_with_index.filter_map do |(id, distinct_id, time), index|
      mixpanel_replay_link(id, distinct_id: distinct_id, time: time, label: "Replay #{index + 1}")
    end
    safe_join(links, " ") if links.any?
  end

  def mixpanel_session_link(session, text = nil)
    link_to (text || l(session.started_at, format: :short)), mixpanel_session_path(session.id), class: "font-medium text-slate-900 hover:underline"
  end

  def mixpanel_visitor_link(id, text = nil)
    return "—" if id.blank?

    link_to (text || id.to_s.first(8)), mixpanel_visitor_path(id), class: "font-mono text-xs text-slate-700 hover:underline", title: id
  end

  # The filter picks the sessions it lists: those that visited the page, or
  # with :landing those that began on it.
  def mixpanel_page_link(path, title: nil, filter: :visited)
    return tag.span("—", class: "text-slate-400") if path.blank?

    # Capped, so a long path is cut short rather than pushing a table's
    # figures out of its card.
    tag.div(class: "max-w-xs") do
      blog_page_link(path, mixpanel_sessions_path(filter: path, **(@period&.query || {})), title: title || path, truncate: true)
    end
  end

  def mixpanel_source(session)
    parts = [session.source.presence, session.referring_domain&.delete_prefix("www.")].compact.uniq
    parts << "“#{session.campaign}”" if session.campaign.present?
    parts.any? ? parts.join(" · ") : "direct"
  end

  def mixpanel_place(record)
    [record.city.presence, record.country.presence && country_label(record.country)].compact.join(", ").presence || "—"
  end

  def mixpanel_seconds(seconds)
    seconds ? engagement_duration(seconds) : "—"
  end

  def mixpanel_vital_value(vital_or_metric, value = nil)
    metric = vital_or_metric.respond_to?(:metric) ? vital_or_metric.metric : vital_or_metric
    value = vital_or_metric.p75 if value.nil? && vital_or_metric.respond_to?(:p75)
    return "—" if value.nil?

    metric == "CLS" ? number_with_precision(value, precision: 3) : "#{number_with_delimiter(value.round)} ms"
  end

  def mixpanel_offset(time, start)
    return "" unless time && start

    seconds = (time - start).round
    seconds.negative? ? "" : "+#{engagement_duration(seconds)}"
  end

  private

  def mixpanel_client
    @mixpanel_client ||= Mixpanel::Client.new
  end
end
