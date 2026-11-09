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
end
