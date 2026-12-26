# encoding: UTF-8

# Charts of one figure that more than one page shows, so it's drawn, coloured
# and named alike wherever it is.
module SharedChartsHelper
  def search_clicks_chart(search, granularity, noun:, previous_name: search.period.previous.to_s, **options)
    search_figure_chart(search, granularity, :clicks, noun: noun, previous_name: previous_name, **options)
  end

  def search_impressions_chart(search, granularity, noun:, previous_name: search.period.previous.to_s, **options)
    search_figure_chart(search, granularity, :impressions, noun: noun, previous_name: previous_name, style: :line, **options)
  end

  def search_chart(search, granularity, figure, **options)
    if figure.field == :impressions
      search_impressions_chart(search, granularity, **options)
    else
      search_clicks_chart(search, granularity, **options)
    end
  end

  def chart_figure_picker(figure, label)
    chart_param_picker(
      figure.param,
      "Figure of #{label}",
      ChartFigure::CHOICES,
      figure.key
    )
  end

  def chart_pickers(*pickers)
    tag.div(
      safe_join(pickers.compact),
      class: "flex flex-wrap items-center gap-2"
    )
  end

  def crawl_ages_chart(ages, engine)
    ranking_chart(
      graded_rows(ages),
      total: ages.values.sum,
      x_title: "Pages",
      y_title: "Last crawled",
      label: "Checked pages by how long since #{engine} last crawled them"
    )
  end

  def positions_chart(counts, figure, previous: nil, previous_name: nil)
    ranking_chart(
      graded_rows(counts),
      total: counts.values.sum,
      x_title: figure,
      y_title: "Average position",
      label: "#{figure} by average position",
      previous: previous,
      previous_name: previous_name
    )
  end

  def delays_chart(delays, step:, label:)
    time_chart(delays.counts.to_a, x_title: "Days from publishing to #{step}", y_title: "Entries", label: label)
  end

  def recaptcha_scores_chart(histogram, figure, label:, previous: nil, previous_name: nil)
    time_chart(
      histogram.to_a,
      x_title: "reCAPTCHA score",
      y_title: figure,
      label: "#{label}, 0 likely a bot, 1 likely a person",
      legend: (figure if previous),
      previous: previous,
      previous_name: previous_name
    )
  end

  def ai_share_chart(dates, shares, figure: "impressions", earlier: nil, earlier_name: nil, unsettled: nil)
    compared_time_chart(
      dates.zip(shares),
      previous: earlier,
      previous_name: earlier_name,
      y_title: "AI share (%)",
      unit: "%",
      style: :line,
      unsettled: unsettled,
      label: "AI Overviews and AI Mode #{figure} as a share of search #{figure} per day"
    )
  end

  # The sources disagree on the case of a device's name.
  def device_chart(counts, unit:, label:, empty:, previous: nil, previous_name: nil)
    counts, previous = [counts, previous].map do |figures|
      figures&.transform_keys { |name| name.to_s.humanize }
    end
    parts = [donut_chart(counts, label: label, unit: unit, empty: empty)]
    if previous
      parts << donut_comparison(counts, previous, unit: unit, previous_name: previous_name)
    end
    safe_join(parts)
  end

  private

  def search_figure_chart(search, granularity, field, noun:, previous_name:, **options)
    period = search.period
    dates = (period.from..period.to).to_a
    compared_time_chart(
      granularity.dates(dates).zip(granularity.sums(dates, search.daily(field))),
      previous: (granularity.sums_for(period.previous, search.daily(field, period.previous)) if search.compared?),
      previous_name: previous_name,
      y_title: field.to_s.capitalize,
      label: "#{noun} #{field} per #{granularity.by}",
      per: granularity.per,
      **options
    )
  end
end
