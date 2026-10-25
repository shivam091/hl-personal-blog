# encoding: UTF-8

module FilteringHelper
  def search_panel(filtering, keep: [])
    sorting = keep.find { |state| state.is_a?(Sorting) }
    list = SavedSearch.list_for(controller_path: controller_path, layout: @layout)
    render "shared/filtering/search_panel", filtering: filtering, keep: keep, sorting: sorting, list: list
  end

  # Found among what a bar keeps, so a screen filtered by country needs to
  # pass nothing more to offer leaving one out.
  def country_filtering(states)
    states.grep(Filtering).find(&:country_field)
  end

  # A multi-select's values go back as name[] so the form reads them as the
  # link would.
  def hidden_query_fields(query)
    safe_join(query.compact.flat_map do |name, value|
      if value.is_a?(Array)
        value.map { |item| hidden_field_tag("#{name}[]", item, id: nil) }
      else
        [hidden_field_tag(name, value, id: nil)]
      end
    end)
  end

  # Only one chip is being removed, so a multi-select has to keep its other
  # values.
  def chip_removal(filtering, param, value)
    {param => (value ? (Array(filtering.values[param]) - [value]).presence : nil)}
  end

  # A search that finds nothing says so, rather than reading as an empty list.
  def empty_list_state(filtering, match:, none:)
    filtered = filtering.filtered?
    render "shared/empty_state", message: filtered ? match : none, icon: filtered ? "search" : "inbox"
  end

  def filter_tabs(filtering, counts:, keep: [])
    render "shared/filtering/tabs", filtering: filtering, counts: counts, keep: keep
  end

  # From the tabs' own counts, so the chart and the tabs can't disagree.
  def tabs_chart(filtering, counts:, colors:, label:, keep: [])
    tabs = filtering.tabs
    shown = tabs.options.select { |_, key| key && counts[key].positive? }.sort_by do |_, key|
      -counts[key]
    end
    ranking_chart(
      shown.map { |name, key| [name, counts[key], *colors.fetch(key)] },
      total: shown.sum { |_, key| counts[key] },
      x_title: "Pages",
      y_title: "State",
      label: label,
      links: shown.to_h do |name, key|
        [name, list_url(filtering, *keep, tabs.name => nil, **filtering.tab_query(key))]
      end
    )
  end
end
