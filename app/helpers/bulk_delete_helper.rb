# encoding: UTF-8

module BulkDeleteHelper
  BULK_DELETE_BUTTON_CLASS = "inline-flex items-center gap-1.5 rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm font-medium text-red-700 shadow-sm hover:border-red-300 hover:bg-red-50 disabled:cursor-not-allowed disabled:opacity-50 disabled:hover:border-slate-300 disabled:hover:bg-white"
  # Nudged down to sit on the 20px text line beside it.
  ROW_CHECKBOX_CLASS = "my-0.5 block size-4 rounded border-slate-300 accent-slate-900"
  ROW_DELETE_CLASS = "inline-flex rounded-md p-1.5 text-red-600 hover:bg-red-50 hover:text-red-700"

  # The row checkboxes join the form through their form attribute, since
  # each row's own buttons are forms and forms can't nest.
  def bulk_delete_list(url, one:, many:, &list)
    tag.div(data: {
      controller: "bulk-select",
      bulk_select_one_value: one,
      bulk_select_many_value: many,
      bulk_select_confirm_value: "Delete {items}? This can't be undone."
    }) do
      form = form_with(
        url: url,
        method: :delete,
        id: "bulk-delete",
        class: "mb-3 flex items-center justify-between gap-3",
        data: {
          bulk_select_target: "form",
          turbo_confirm: "Delete the selected #{many}? This can't be undone."
        }
      ) do
        safe_join([
          tag.p("No #{many} selected", class: "text-sm text-slate-600", aria: {live: "polite"}, data: {bulk_select_target: "count"}),
          tag.button(type: "submit", disabled: true, data: {bulk_select_target: "submit"}, class: BULK_DELETE_BUTTON_CLASS) do
            safe_join([icon("trash", size: 14), "Delete selected"], "\n")
          end
        ])
      end
      safe_join([form, capture(&list)])
    end
  end

  def select_all_heading(many)
    tag.th(scope: "col", class: "w-9 py-2.5 pr-1 pl-3") do
      tag.input(
        type: "checkbox",
        class: ROW_CHECKBOX_CLASS,
        aria: {label: "Select all #{many} on this page"},
        data: {bulk_select_target: "all", action: "bulk-select#toggleAll"}
      )
    end
  end

  # The record is named the same way by its checkbox and its buttons, so
  # one phrase such as "the log for GET /" is passed for all of them.
  def select_row_cell(record, name)
    tag.td(class: "py-2 pr-1 pl-3") do
      tag.input(
        type: "checkbox",
        name: "ids[]",
        value: record.id,
        form: "bulk-delete",
        class: ROW_CHECKBOX_CLASS,
        aria: {label: "Select #{name}"},
        data: {
          bulk_select_target: "item",
          action: "bulk-select#update"
        }
      )
    end
  end

  def row_delete_button(url, name)
    button_to url, method: :delete, title: "Delete", form: {data: {turbo_confirm: "Delete #{name}? This can't be undone."}},
      class: ROW_DELETE_CLASS, aria: {label: "Delete #{name}"} do
      icon("trash")
    end
  end
end
