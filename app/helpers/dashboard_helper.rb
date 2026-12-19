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

  HIGHER_IS_BETTER = Kpi.new(lower_is_better: false)
  LOWER_IS_BETTER = Kpi.new(lower_is_better: true)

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

  # The frontend swaps dots for underscores, since MongoDB reads a dot in a
  # key as a path; hostnames have no underscores, so swapping back is safe.
  def referrer_host(key)
    key.to_s.tr("_", ".")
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
end
