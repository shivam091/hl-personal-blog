# encoding: UTF-8

module FilteringHelper
  def search_panel(filtering, keep: [])
    sorting = keep.find { |state| state.is_a?(Sorting) }
    list = SavedSearch.list_for(controller_path: controller_path, layout: @layout)
    render "shared/filtering/search_panel", filtering: filtering, keep: keep, sorting: sorting, list: list
  end

  # A multi-select's values go back as name[] so the form reads them as the
  # link would.
  def hidden_query_fields(query)
    safe_join(query.compact.flat_map do |name, value|
      value.is_a?(Array) ? value.map { |item| hidden_field_tag("#{name}[]", item, id: nil) } : [hidden_field_tag(name, value, id: nil)]
    end)
  end

  # What's left of a search once one chip is removed: a multi-select keeps
  # its other values.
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
end
