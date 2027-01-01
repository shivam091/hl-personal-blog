# encoding: UTF-8

# The period bar's dropdown menus share their look, so a choice reads the
# same in each of them.
module MenuHelper
  MENU_LINK_CLASS = "flex items-center justify-between gap-3 rounded-md px-3 py-2 hover:bg-slate-100"
  MENU_ITEM_CURRENT_CLASS = "font-medium text-slate-900"
  MENU_ITEM_IDLE_CLASS = "text-slate-700"
  MENU_DISCLOSURE_CLASS = "group flex w-full items-center justify-between rounded-md px-3 py-2 hover:bg-slate-100"
  MENU_FIELD_CLASS = "h-9 w-full min-w-0 rounded-md border border-slate-300 bg-white px-3 text-sm text-slate-900 shadow-sm focus:border-slate-500 focus:ring-1 focus:ring-slate-500 focus:outline-none"
  MENU_SUBMIT_CLASS = "inline-flex h-9 items-center justify-center rounded-md bg-slate-900 px-3 text-sm font-medium text-white shadow-sm hover:bg-slate-700"
  DROPDOWN_DATA = {
    controller: "dropdown",
    action: "keydown->dropdown#closeWithKeyboard turbo:before-cache@document->dropdown#close"
  }.freeze

  def menu_disclosure_class = MENU_DISCLOSURE_CLASS

  def menu_field_class = MENU_FIELD_CLASS

  def menu_submit_class = MENU_SUBMIT_CLASS

  def dropdown_data = DROPDOWN_DATA

  def menu_item_class(current) = current ? MENU_ITEM_CURRENT_CLASS : MENU_ITEM_IDLE_CLASS

  # The check, as well as aria-current, so the choice in effect shows at a glance.
  def menu_link(url, current, extra: nil, **options, &label)
    link_to url, aria: {current: (current ? "true" : nil)}, **options, class: [MENU_LINK_CLASS, extra, menu_item_class(current)] do
      parts = [capture(&label)]
      parts << icon("check", size: 14, class: "text-slate-500") if current
      safe_join(parts)
    end
  end
end
