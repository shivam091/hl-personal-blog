# encoding: UTF-8

module PageStatsHelper
  # Busiest first so what matters is read first; ties fall back to the key
  # so the order doesn't shuffle between page loads.
  def ranked_counts(counts)
    counts.map { |key, count| [key, count.to_i] }.sort_by do |key, count|
      [-count, key.to_s]
    end
  end

  # The frontend keys days as strings; one it wrote oddly is shown as-is
  # rather than breaking the page.
  def day_label(day)
    tag.time(l(Date.iso8601(day.to_s)), datetime: day)
  rescue Date::Error
    day
  end

  def time_or_dash(time)
    time ? time_tag(time) : "—"
  end

  def like_rate_ranking(like_rates)
    colors = [[ChartsHelper::SHARE_SWATCHES[0], ChartsHelper::SHARE_COLORS[0]], [ChartsHelper::SHARE_OTHER_SWATCH, ChartsHelper::SHARE_OTHER_COLOR]]
    like_rates.compact.zip(colors).map do |(name, rate), swatch_and_color|
      [name, rate, *swatch_and_color]
    end
  end

  def page_view_stats(page_view)
    [
      [
        "Views",
        short_count(page_view.visitor_count),
        "text-slate-900",
        "eye",
        "Every human view of this page, all time, a reader coming back counted each time. Bots are counted apart."],
      [
        "Unique visitors",
        short_count(page_view.unique_visitor_count),
        "text-slate-900",
        "users",
        "Readers counted once a day by a keyed hash of their IP, all time: someone who came back on another day counts again, and readers sharing an IP count as one."
      ],
      [
        "Engaged views",
        engaged_view_count(page_view)&.then { |count| short_count(count) } || "—",
        "text-slate-900",
        "mouse-pointer",
        engaged_views_hint
      ],
      [
        "Bot views",
        short_count(page_view.bot_count),
        "text-slate-900",
        "activity",
        "Views from crawlers and automated browsers, left out of every other figure."
      ],
      [
        "Countries",
        number_with_delimiter(page_view.countries.except(CountryCodes::UNKNOWN).size),
        "text-slate-900",
        "globe",
        "Countries this page has had views from, all time."
      ]
    ]
  end

  # Times are set smaller to fit a tile, on the counts' line height so
  # they sit level with them.
  def page_like_stats(page_like)
    [
      [
        "Likes",
        short_count(page_like.like_count),
        "text-slate-900",
        "heart",
        "Likes of this page, all time. Each IP address can like a page once."
      ],
      [
        "Countries",
        number_with_delimiter(page_like.countries.except(CountryCodes::UNKNOWN).size),
        "text-slate-900",
        "globe",
        "Countries this page has been liked from. Likes from before they were dated have no country, so they aren't counted here."
      ],
      [
        "First liked",
        time_or_dash(page_like.created_at),
        "text-sm leading-7 text-slate-900",
        "clock",
        "When this page got its first like."
      ],
      [
        "Last liked",
        time_or_dash(page_like.updated_at),
        "text-sm leading-7 text-slate-900",
        "clock",
        "When this page got its latest like."
      ]
    ]
  end

  def page_search_measures(daily, metrics = google_search_metrics)
    metrics.select { |metric| daily.key?(metric.field) }.map do |metric|
      ChartsHelper::Measure.new(
        name: metric.label,
        values: daily.fetch(metric.field),
        color: metric.color,
        dashed: metric.format != :count,
        inverted: metric.lower_is_better,
        whole: metric.format == :count,
        tick: ->(value) { axis_value(value, metric.format) },
        reading: ->(value) { metric_value(value, metric.format) }
      )
    end
  end
end
