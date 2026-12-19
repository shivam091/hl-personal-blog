# encoding: UTF-8

module MetricTabsHelper
  METRIC_TAB_CLASS = "-mb-px cursor-pointer border-b-2 border-transparent py-2 text-sm font-medium text-slate-500 hover:text-slate-900 " \
    "focus-visible:outline-2 focus-visible:outline-slate-900 aria-selected:border-slate-900 aria-selected:text-slate-900"

  def metric_tab_class = METRIC_TAB_CLASS

  # The first tab starts selected, so the card opens on its main list before the script runs; a card that
  # remembers the tab picked passes it as selected.
  def metric_tab_attributes(id, field, index, selected: index.zero?)
    {
      type: "button",
      role: "tab",
      id: "#{id}-tab-#{field}",
      tabindex: (selected ? 0 : -1),
      aria: {selected: selected.to_s, controls: "#{id}-panel-#{field}"},
      data: {
        metric_tabs_target: "tab",
        action: "metric-tabs#select",
        field: field
      }
    }
  end

  def metric_tab_panel_attributes(id, field, index, selected: index.zero?)
    {
      role: "tabpanel",
      id: "#{id}-panel-#{field}",
      aria: {labelledby: "#{id}-tab-#{field}"},
      hidden: !selected,
      data: {metric_tabs_target: "panel"}
    }
  end
end
