# encoding: UTF-8

module MixpanelHelper
  # In the order a reader moves through the section, so the tabs read as a tour.
  TABS = {
    "Overview" => :mixpanel_overview_path,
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

  def mixpanel_tabs(period = @period)
    tag.nav(class: "mb-6 flex flex-wrap gap-1 border-b border-slate-200", aria: {label: "Mixpanel reports"}) do
      safe_join(TABS.map do |label, route|
        url = public_send(route, **period.query)
        current = current_page?(public_send(route)) || (label == "Sessions" && controller_name == "sessions") ||
          (label == "Visitors" && controller_name == "visitors") || (label == "Events" && controller_name == "events")
        link_to label, url, aria: {current: (current ? "page" : nil)},
          class: ["-mb-px border-b-2 px-3 py-2 text-sm font-medium",
            current ? "border-slate-900 text-slate-900" : "border-transparent text-slate-500 hover:border-slate-300 hover:text-slate-800"]
      end)
    end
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
      class: "inline-flex items-center gap-1 text-xs font-medium whitespace-nowrap text-slate-700 hover:text-slate-900 hover:underline" do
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

  def mixpanel_page_link(path, title: nil)
    return tag.span("—", class: "text-slate-400") if path.blank?

    # Capped, so a long path is cut short rather than pushing a table's
    # figures out of its card.
    tag.div(class: "max-w-xs") do
      blog_page_link(path, mixpanel_sessions_path(page: path, **(@period&.query || {})), title: title || path, truncate: true)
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
