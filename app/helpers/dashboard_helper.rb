# encoding: UTF-8

module DashboardHelper
  Kpi = Struct.new(
    :metric,
    :label,
    :icon,
    :hint,
    :lower_is_better,
    keyword_init: true
  )

  KPIS = [
    Kpi.new(
      metric: :views,
      label: "Views",
      icon: "eye",
      hint: "Human page views; bots are counted apart and left out."
    ),
    Kpi.new(
      metric: :likes,
      label: "Likes",
      icon: "heart",
      hint: "Likes given in the period; each IP address can like a page once. Likes from before they were dated fall in no period."
    ),
    Kpi.new(
      metric: :subscribers,
      label: "Subscribers",
      icon: "users",
      hint: "New newsletter sign-ups in the period."
    ),
    Kpi.new(
      metric: :messages,
      label: "Messages",
      icon: "message-square",
      hint: "Messages sent through the contact form."
    )
  ].freeze

  HIGHER_IS_BETTER = Kpi.new(lower_is_better: false)
  LOWER_IS_BETTER = Kpi.new(lower_is_better: true)

  # Matched on host because that's all the frontend stores, and on whole
  # labels so t.co doesn't claim microsoft.com. Ordered, since a search
  # engine's mail host (mail.google.com) is Email and its assistant
  # (gemini.google.com) is AI; Google and Yahoo only on their search hosts,
  # since a reader from Docs, News or Translate didn't search. Mirrors
  # Mixpanel's traffic sources, so a visit lands in the same group in both.
  REFERRER_GROUPS = {
    "Email" => /(\A|\.)(mail\.(google|yahoo|yandex|naver|proton)|outlook\.(live|office|office365)|email\.seznam)\./,
    "AI" => /(\A|\.)(chatgpt\.com|openai\.com|perplexity\.ai|claude\.ai|gemini\.google\.com|copilot\.microsoft\.com|chat\.deepseek\.com|grok\.com|meta\.ai|you\.com|phind\.com|asistent\.seznam\.cz)\z/,
    "Search" => /\A(www\.)?(google|yahoo)\.|(\A|\.)search\.(yahoo|brave)\.|(\A|\.)(bing|duckduckgo|yandex|baidu|ecosia|kagi|startpage|qwant|naver|seznam|mojeek)\.|googlequicksearchbox\z/,
    "Social" => /(\A|\.)(t\.co|x\.com|twitter\.com|linkedin\.com|lnkd\.in|com\.linkedin\.android|facebook\.com|fb\.me|instagram\.com|threads\.(net|com)|bsky\.app|reddit\.com|youtube\.com|pinterest\.com|tiktok\.com|quora\.com|tumblr\.com|substack\.com|medium\.com|news\.ycombinator\.com|lobste\.rs|dev\.to|daily\.dev|hashnode\.com|github\.com|stackoverflow\.com|stackexchange\.com|discord\.com|discordapp\.com|t\.me|wa\.me|whatsapp\.com|slack\.com|fosstodon\.org|hachyderm\.io|infosec\.exchange|mstdn\.social|techhub\.social)\z|(\A|\.)mastodon\./,
    "Direct" => /\Adirect\z/,
    "Internal" => /\Ainternal\z/
  }.freeze

  def google_search_metrics
    Google::SearchConsole::PerformanceController::METRICS
  end

  def bing_search_metrics
    Bing::PerformanceController::METRICS
  end

  def yandex_search_metrics
    Yandex::PerformanceController::METRICS
  end

  def search_unsettled_from
    return @search_unsettled_from if defined?(@search_unsettled_from)

    @search_unsettled_from = Google::SearchConsole::FinalDate.first_incomplete_date
  end

  # A rate on a handful of views is noise, so it's withheld rather than
  # shown as a confident percentage.
  def rate_or_dash(rate)
    if rate
      number_to_percentage(rate * 100, precision: 1)
    else
      tag.span("—", class: "text-slate-500", title: "Too few views for a meaningful rate")
    end
  end

  def lifetime_totals(page_views, field)
    page_views.each_with_object(Hash.new(0)) do |page_view, totals|
      page_view.public_send(field).each do |key, count|
        totals[key] += count.to_i
      end
    end
  end

  def referrer_groups(referrers)
    referrers.each_with_object(Hash.new(0)) do |(key, count), groups|
      host = referrer_host(key)
      groups[REFERRER_GROUPS.find { |_, pattern| host.match?(pattern) }&.first || "Other sites"] += count
    end
  end

  # The frontend swaps dots for underscores, since MongoDB reads a dot in a
  # key as a path; hostnames have no underscores, so swapping back is safe.
  def referrer_host(key)
    key.to_s.tr("_", ".")
  end

  # Direct and Internal are markers rather than hosts, so they're named like
  # the referrer groups.
  def referrer_label(key)
    host = referrer_host(key)
    host.include?(".") ? host : host.capitalize
  end

  def referrer_hosts(referrers)
    referrers.each_with_object(Hash.new(0)) do |(key, count), hosts|
      hosts[referrer_host(key)] += count
    end
  end

  # Keys cut short or written oddly can decode to the same parts, so their
  # counts are added rather than one hiding the other.
  def campaign_counts(campaigns)
    campaigns.each_with_object(Hash.new(0)) do |(key, count), totals|
      totals[PageView.campaign(key)] += count.to_i
    end.sort_by { |campaign, count| [-count, campaign.to_a] }
  end

  def country_counts(counts)
    counts.transform_keys { |code| country_label(code) }
  end

  # Only compared once both periods are fully covered by markers, so a rise
  # isn't just the markers reaching further back.
  def visitors_change(stats)
    return unless stats.visitors_complete?

    previous = stats.period.previous
    metric_change(stats.unique_visitors, (stats.unique_visitors(previous) if stats.visitors_complete?(previous)), HIGHER_IS_BETTER)
  end

  # Lower is better for a position, so a falling number shows as a gain.
  def position_change(current, previous)
    if previous.nil?
      return tag.span("New", class: "text-xs font-medium text-slate-500")
    end
    if current.nil? || (current - previous).abs < 0.05
      return tag.span("—", class: "text-slate-500")
    end

    better = current < previous
    tag.span(
      class: ["inline-flex items-center gap-0.5 font-medium tabular-nums", better ? "text-emerald-700" : "text-red-700"],
      title: "Was #{number_with_precision(previous, precision: 1)}"
    ) do
      safe_join([icon(better ? "arrow-up" : "arrow-down", size: 12), number_with_precision((current - previous).abs, precision: 1)])
    end
  end

  # Every search engine reports the same metrics, so their tiles are drawn
  # alike.
  def search_metric_tiles(source, metrics)
    totals = source.totals
    previous = source.previous_totals
    tag.dl(class: "grid grid-cols-2 gap-3 px-4 pt-3") do
      safe_join(
        metrics.map do |metric|
          render "dashboard/tile", label: metric.label, tile_icon: metric.icon, hint: metric.hint,
            value: short_metric_value(totals.value(metric.field), metric.format),
            spark: (source.daily(metric.field).map(&:to_i) if %i[clicks impressions].include?(metric.field)),
            change: metric_change(totals.value(metric.field), previous&.value(metric.field), metric), compared_with: source.period.previous
        end,
        "\n"
      )
    end
  end

  def empty_sync_note(text, label, path, note_class: empty_note_class)
    tag.p(safe_join([text, link_to(label, path, class: "font-medium text-slate-700 underline hover:text-slate-900")], "\n"), class: note_class)
  end

  def card_more_footer(label, url)
    tag.p(more_link(label, url), class: "#{card_footer_class} text-xs")
  end

  # The outer columns take the card's own padding, so they line up with the
  # text above and below the table.
  def card_th(content = nil, edge: false, **attributes, &block)
    tag.th(content, scope: "col", class: [edge ? "px-4" : "px-2", "py-1.5 text-left font-medium"], **attributes, &block)
  end

  def count_meter(part, whole, of:, label:)
    tag.div do
      safe_join(
        [
          tag.p(class: "mb-1.5 flex items-baseline justify-between text-sm") do
            safe_join(
              [
                tag.span(safe_join(
                  [tag.span(number_with_delimiter(part), class: "font-semibold tabular-nums"),
                    tag.span("of #{number_with_delimiter(whole)} #{of}", class: "text-slate-500")],
                  "\n"
                )),
                tag.span(count_share(part, whole), class: "font-medium tabular-nums")
              ],
              "\n"
            )
          end,
          meter(part, whole, label: label)
        ],
        "\n"
      )
    end
  end

  # Days before visitors were counted are gaps rather than zeros, and a
  # day's repeat views are what's left once each visitor's first is taken out.
  def audience_series(views, visitors, counted)
    [
      ChartsHelper::Series.new(
        name: "Unique visitors",
        values: counted.each_index.map { |i| visitors[i] if counted[i] },
        color: ChartsHelper::SHARE_COLORS[0]
      ),
      ChartsHelper::Series.new(
        name: "Repeat views",
        values: counted.each_index.map do |i|
          [views[i] - visitors[i], 0].max if counted[i] && views[i]
        end,
        color: ChartsHelper::SHARE_COLORS[1]
      )
    ]
  end

  def bot_hits_line(bots_daily)
    ChartsHelper::Measure.new(
      name: "Bot hits",
      values: bots_daily,
      color: ChartsHelper::LINE_COLORS.first,
      whole: true,
      tick: ->(value) { compact_number(value) },
      reading: ->(value) { number_with_delimiter(value.to_i) }
    )
  end

  # The busiest pages, then the countries busiest across just those pages,
  # so no column is empty for the rows shown.
  def heatmap_axes(cells)
    pages = ranked_counts(cells.transform_values do |countries|
      countries.values.sum
    end).first(15).map(&:first)
    country_totals = pages.each_with_object(Hash.new(0)) do |slug, totals|
      cells[slug].each { |code, value| totals[code] += value.to_i }
    end
    countries = ranked_counts(country_totals).reject { |_, total| total.zero? }.first(10).map(&:first)
    [
      pages,
      countries,
      pages.flat_map { |slug| countries.map { |code| cells[slug][code] } }.max.to_i
    ]
  end

  def inbox_meta(country, time)
    tag.span(safe_join([country_label(country), "·", time_or_dash(time)], "\n"), class: "text-xs text-slate-500")
  end

  # A page linking to the dashboard leaves out the dashboard's own defaults, or
  # it would open there on another period than the one being read.
  def dashboard_period_query
    @dashboard_period_query ||= @period.query_for(**(@layout.is_a?(DashboardLayout) ? @layout : DashboardLayout.current).period_defaults)
  end
end
