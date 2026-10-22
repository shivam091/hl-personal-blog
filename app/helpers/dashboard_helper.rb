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
end
