# encoding: UTF-8

module SortingHelper
  SORT_ARROWS = {
    "asc" => "M8 13V3M4.5 6.5 8 3l3.5 3.5",
    "desc" => "M8 3v10M4.5 9.5 8 13l3.5-3.5",
    nil => "M5 3v10M2.5 10.5 5 13l2.5-2.5M11 13V3M8.5 5.5 11 3l2.5 2.5"
  }.freeze

  def sort_header(sorting, label, column, keep: [], **options, &block)
    active = sorting.sorted_by?(column)

    tag.th(scope: "col", aria: {sort: sorting.aria_sort(column)}, **options) do
      link = link_to list_url(*keep, **sorting.toggle_query(column)), class: "group inline-flex items-center gap-1 hover:text-slate-900" do
        safe_join([label, sort_arrow(active ? (sorting.direction == "asc" ? "asc" : "desc") : nil)])
      end
      block ? safe_join([link, capture(&block)]) : link
    end
  end

  private

  # So a row of headers doesn't read as a row of controls, and a heading
  # doesn't shift when its arrows appear.
  def sort_arrow(direction)
    tag.svg(
      viewBox: "0 0 16 16",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": "1.6",
      aria: {hidden: true},
      class: ["h-3.5 w-3.5 shrink-0", direction ? "text-slate-900" : "invisible text-slate-500 group-hover:visible group-focus-visible:visible"]
    ) do
      tag.path(d: SORT_ARROWS.fetch(direction), "stroke-linecap": "round", "stroke-linejoin": "round")
    end
  end
end
