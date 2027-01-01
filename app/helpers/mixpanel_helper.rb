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
  # By what each interaction is, so its card reads at a glance.
  INTERACTION_ICONS = {
    "shares" => "send",
    "copies" => "copy",
    "copy-kinds" => "copy",
    "sandbox-downloads" => "download",
    "sandbox-external" => "external-link",
    "sandbox-edits" => "pencil",
    "demos" => "mouse-pointer",
    "contact-links" => "message-square",
    "downloads" => "download",
    "covers" => "image",
    "not-found" => "alert-circle",
    "consent" => "cookie"
  }.freeze
  ISSUE_TILES = {
    "rage_click" => ["Rage clicks", "alert-triangle"],
    "dead_click" => ["Dead clicks", "mouse-pointer"],
    "js_error" => ["Script errors", "bug"]
  }.freeze
  # Only trouble is worth watching back, so only these events link to their replay.
  REPLAYED_EVENTS = %w[$mp_rage_click $mp_dead_click js_error].freeze
  # CLS is a score rather than a time, so its change reads as one.
  CLS_MEASURE = CompareHelper::Measure.new(true, :score)

  # Scrolled sideways rather than wrapped, as Search Console's breakdowns are, since the section is one link in the
  # menu and these are how its pages are reached. The tab open is named in the breadcrumbs, ahead of anything the
  # page adds, as the menu no longer names it.
  def mixpanel_tabs
    current_label = mixpanel_current_tab
    if current_label && current_label != TABS.keys.first
      route = TABS.fetch(current_label)
      # Linked unless the tab is open unfiltered, as from a record's page, a search or a filter tab it leads back to the whole list.
      filtered = request.query_parameters.except(*@period.query.keys.map(&:to_s), "page").any?
      linked = !current_page?(public_send(route)) || filtered
      page_breadcrumbs.unshift([current_label, (public_send(route, **@period.query) if linked)])
    end

    tag.nav(class: "mb-6 flex gap-1 overflow-x-auto border-b border-slate-200 text-sm [scrollbar-width:none]", aria: {label: "Mixpanel reports"}) do
      safe_join(TABS.map do |label, route|
        mixpanel_tab_link(label, public_send(route, **@period.query), label == current_label)
      end)
    end
  end

  # One look for the section's tabs and Explore's breakdowns, so the two rows read as the same kind of choice.
  def mixpanel_tab_link(label, url, current)
    link_to label, url, aria: {current: (current ? "page" : nil)},
      class: ["-mb-px border-b-2 px-3 py-2 whitespace-nowrap",
        current ? "border-slate-900 font-medium text-slate-900" : "border-transparent text-slate-600 hover:border-slate-300 hover:text-slate-900"]
  end

  def mixpanel_exports
    page = if controller_name == "reports"
      action_name
    else
      (controller_name if action_name == "index")
    end
    exports = Mixpanel::Exports::Base.for(page) if page
    return [] unless exports

    exports::TABLES.map do |key, (label, description)|
      [label, mixpanel_export_url(key), description]
    end
  end

  # With the page's period, search and sort, so a CSV holds what the page lists.
  def mixpanel_export_url(key)
    list_url(@period, @filtering, @sorting, format: :csv, export: key)
  end

  # In one footer, so a card with a chart and a table doesn't end in two.
  def mixpanel_csv_links(links)
    tag.p(class: "#{card_footer_class} gap-4") do
      safe_join(links.map do |label, key|
        link_to(mixpanel_export_url(key), class: export_class) do
          safe_join([icon("download", size: 12), label], "\n")
        end
      end)
    end
  end

  # A session's, visitor's or event's own page has no tab, so the list it's
  # opened from stays marked.
  def mixpanel_current_tab
    TABS.find { |_, route| current_page?(public_send(route)) }&.first ||
      {
        "sessions" => "Sessions",
        "visitors" => "Visitors",
        "events" => "Events",
        "explore" => "Explore"
      }[controller_name]
  end

  # A figure with its change from the period compared with stacked under it, as on the list pages. The change is
  # left out without an earlier period holding data, so a first period doesn't read as everything new.
  def mixpanel_figure(shown, current, previous, measure, compared:)
    parts = [shown]
    parts << row_change(current, previous, measure) if compared
    safe_join(parts)
  end

  # Rates are much of the section's figures, so each is shown and compared one way throughout.
  def mixpanel_rate_figure(current, previous, compared:, measure: CompareHelper::HIGHER_RATE_IS_BETTER)
    mixpanel_figure(metric_value(current, :percent), current, previous, measure, compared: compared)
  end

  # The same as mixpanel_total_row's cells, so a total reads as its rows do.
  def mixpanel_count_cell(current, previous, measure = CompareHelper::MORE_IS_BETTER)
    [number_with_delimiter(current), current, previous, measure]
  end

  def mixpanel_rate_cell(current, previous, measure = CompareHelper::HIGHER_RATE_IS_BETTER)
    [metric_value(current, :percent), current, previous, measure]
  end

  # A list's total is spaced as its rows are, so its figures line up with
  # theirs, and the label can sit among the cells, so Total stays over a list's
  # name column wherever its layout moves it.
  def mixpanel_total_row(cells, compared:, label: "Total", numbered: false, row_numbers: numbered)
    space = numbered ? "py-2" : "py-1.5"
    cells = [:label, *cells] unless cells.include?(:label)
    tag.tr(class: "bg-white text-slate-900") do
      parts = []
      parts << tag.td if row_numbers
      parts.concat(cells.map do |cell|
        next tag.th(label, scope: "row", class: "px-3 #{space} text-left font-semibold") if cell == :label
        next tag.td if cell.nil?

        shown, current, previous, measure = cell
        tag.td(
          mixpanel_figure(tag.span(shown, class: "font-semibold"), current, previous, measure, compared: compared),
          class: numbered ? "px-3 py-2 whitespace-nowrap tabular-nums" : cell_class
        )
      end)
      safe_join(parts)
    end
  end

  # From the layout, so the headings follow its order, hidden columns and row numbers.
  def mixpanel_layout_heads(layout, sorting, keep:, titles: {})
    heads = layout.visible_columns.map do |column|
      [column.label, (column.key if column.sortable?), titles[column.key]]
    end
    mixpanel_list_heads(sorting, heads, keep: keep, row_numbers: layout.row_numbers?)
  end

  # Keyed by column, so a hidden column's total leaves with it.
  def mixpanel_layout_total_row(layout, cells, **options)
    totals = layout.visible_columns.map { |column| cells[column.key] }
    mixpanel_total_row(totals, numbered: true, row_numbers: layout.row_numbers?, **options)
  end

  # As the other lists head theirs, so a column sorts from its heading.
  # Left is spelled out, as a browser centres a heading that names no side.
  def mixpanel_list_heads(sorting, heads, keep:, row_numbers: true)
    numbered = row_number_heading(nil) if row_numbers
    safe_join([numbered, *heads.map do |label, column, title|
      classes = "px-3 py-2.5 font-semibold whitespace-nowrap text-left"
      if column
        sort_header(sorting, label, column, keep: keep, class: classes, title: title)
      else
        tag.th(label, scope: "col", class: classes, title: title)
      end
    end])
  end

  def mixpanel_event_badge(name)
    tone = EVENT_TONES[name] ||
             (VITAL_TONE if Mixpanel::Event::WEB_VITALS.include?(name)) ||
             (GOAL_TONE if Mixpanel::Session::CONVERSIONS.values.any? do |_, names|
               Array(names).include?(name)
             end) ||
             OTHER_TONE
    link_to name, mixpanel_event_path(name, **(@period&.query || {})), class: "inline-flex rounded px-1.5 py-0.5 font-mono text-xs ring-1 ring-inset #{tone} hover:underline"
  end

  def mixpanel_conversion_badges(keys)
    safe_join(
      Array(keys).map do |key|
        label = Mixpanel::Session::CONVERSIONS.dig(key, 0) || key
        tag.span(key.humanize, title: label, class: "inline-flex rounded px-1.5 py-0.5 text-xs ring-1 ring-inset #{Mixpanel::Session::GOALS.include?(key) ? GOAL_TONE : OTHER_TONE}")
      end,
      " "
    )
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

  # Numbered rather than dated, so a row lists a few of its sessions in little room.
  def mixpanel_session_numbers(ids)
    safe_join(
      ids.each_with_index.map do |id, index|
        link_to("##{index + 1}", mixpanel_session_path(id), class: "hover:underline")
      end,
      " "
    )
  end

  def mixpanel_session_link(session, text = nil)
    link_to (text || l(session.started_at, format: :short)), mixpanel_session_path(session.id), class: "font-medium text-slate-900 hover:underline"
  end

  def mixpanel_visitor_link(id, text = nil)
    return "—" if id.blank?

    link_to (text || id.to_s.first(8)), mixpanel_visitor_path(id), class: "font-mono text-xs text-slate-700 hover:underline", title: id
  end

  def mixpanel_page_link(path, title: nil, filter: :visited)
    return tag.span("—", class: "text-slate-500") if path.blank?

    # Capped, so a long path is cut short rather than pushing a table's
    # figures out of its card.
    tag.div(class: "max-w-xs") do
      blog_page_link(path, mixpanel_sessions_path(filter => path, **(@period&.query || {})), title: title || path, truncate: true)
    end
  end

  def mixpanel_source(session)
    parts = [session.source.presence, session.referring_domain&.delete_prefix("www.")].compact.uniq
    parts << "“#{session.campaign}”" if session.campaign.present?
    parts.any? ? parts.join(" · ") : "direct"
  end

  # What's known of a visit beyond its pages, blanks left out so the list holds only what was recorded.
  def mixpanel_session_details(session)
    issues = {
      "rage clicks" => session.rage_clicks,
      "dead clicks" => session.dead_clicks,
      "script errors" => session.js_errors,
      "poor vitals" => session.poor_vitals
    }
    issues = issues.select { |_, count| count.positive? }.map do |label, count|
      "#{count} #{label}"
    end.join(", ").presence
    preferences = []
    preferences << "dark" if session.prefers_dark
    preferences << "reduced motion" if session.prefers_reduced_motion
    system = preferences.join(", ").presence
    utm = session.utm.map { |key, value| "#{key}=#{value}" }.join(", ").presence
    {
      "Landed on" => session.landing_path,
      "Left from" => session.exit_path,
      "Source" => session.source,
      "Medium" => session.medium,
      "Campaign" => session.campaign,
      "Referrer" => session.referrer,
      "Search engine" => session.search_engine,
      "UTM" => utm,
      "Screen" => session.screen,
      "Theme" => session.theme,
      "System" => system,
      "Cookie answer" => session.consent_status,
      "Subscriber" => session.user_id,
      "Search terms" => session.search_terms.join(", ").presence,
      "Issues" => issues,
      "Bot" => session.bot_name,
      "Session id" => session.id
    }.compact_blank
  end

  def mixpanel_place(record)
    [record.city.presence, record.country.presence && country_label(record.country)].compact.join(", ").presence ||
      "—"
  end

  def mixpanel_seconds(seconds)
    seconds ? engagement_duration(seconds) : "—"
  end

  # Marked as a mean, so a total row's time isn't read as every session's added up.
  def mixpanel_per_session_time(seconds)
    safe_join([mixpanel_seconds(seconds), tag.span(" a session", class: "text-xs font-normal text-slate-500")])
  end

  def mixpanel_decimal(value)
    value ? number_with_precision(value, precision: 1) : "—"
  end

  # Events' rows are hashes, as the list's totals are, so the two share one mean.
  def mixpanel_events_per_session(row)
    row[:count].fdiv(row[:sessions]) if row[:sessions].positive?
  end

  # Already out of 100, so it isn't multiplied as the rates are.
  def mixpanel_scroll(page)
    page.mean_scroll ? "#{page.mean_scroll.round}%" : "—"
  end

  # Compared as the share of the page it reaches, so its change reads as a rate's.
  def mixpanel_scroll_share(page)
    page&.mean_scroll&./(100)
  end

  def mixpanel_vital_value(vital_or_metric, value = nil)
    metric = if vital_or_metric.respond_to?(:metric)
      vital_or_metric.metric
    else
      vital_or_metric
    end
    if value.nil? && vital_or_metric.respond_to?(:p75)
      value = vital_or_metric.p75
    end
    return "—" if value.nil?

    if metric == "CLS"
      number_with_precision(value, precision: 3)
    else
      "#{number_with_delimiter(value.round)} ms"
    end
  end

  def mixpanel_vital_measure(metric)
    metric == "CLS" ? CLS_MEASURE : CompareHelper::SLOWER_IS_WORSE
  end

  def mixpanel_vital_class(vital)
    web_vital_rating_class(vital.rating&.underscore&.to_sym)
  end

  # A property's number in its own unit, as its name is all that says what it measures.
  def mixpanel_property_number(event, key, value)
    return "—" if value.nil?
    if mixpanel_vital_reading?(event, key)
      return mixpanel_vital_value(event, value)
    end
    return mixpanel_seconds(value) if key.end_with?("_seconds")

    key.end_with?("_percent") ? "#{value.round}%" : number_with_delimiter(value)
  end

  def mixpanel_property_measure(event, key)
    if mixpanel_vital_reading?(event, key)
      mixpanel_vital_measure(event)
    else
      CompareHelper::MORE_IS_BETTER
    end
  end

  def mixpanel_offset(time, start)
    return "" unless time && start

    seconds = (time - start).round
    seconds.negative? ? "" : "+#{engagement_duration(seconds)}"
  end

  private

  def mixpanel_vital_reading?(event, key)
    key == "metric_value" && Mixpanel::Event::WEB_VITALS.include?(event)
  end

  def mixpanel_client
    @mixpanel_client ||= Mixpanel::Client.new
  end
end
