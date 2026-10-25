# encoding: UTF-8

# Whole class strings, because Tailwind only generates the classes it finds
# written out in full.
module ViewClassesHelper
  EMPTY_NOTE_CLASS = "px-4 py-3 text-sm text-slate-500"
  FOOTNOTE_CLASS = "border-t border-slate-200 px-4 py-2 text-xs text-slate-500"
  LEAD_NOTE_CLASS = "border-b border-slate-200 px-4 py-2 text-xs text-slate-500"
  CARD_FOOTER_CLASS = "flex justify-end border-t border-slate-200 px-4 py-2"
  PAGE_TITLE_CLASS = "text-2xl font-semibold tracking-tight"
  # The actions always go under the title, so they sit in the same place on
  # every page rather than beside it only when the title is short enough.
  # Only the title stretches, so its description isn't wrapped short; a
  # stretched button would read as a bar rather than a button.
  PAGE_HEADER_CLASS = "mb-6 flex flex-col items-start gap-4 [&>:first-child]:w-full"
  SPLIT_GRID_CLASS = "mb-6 grid items-start gap-6 lg:grid-cols-2"
  # For the one action a page is for, such as a sync, so it stands out from exports beside it.
  PRIMARY_BUTTON_CLASS = "inline-flex items-center gap-1.5 rounded-md bg-slate-900 px-3 py-1.5 text-sm font-medium text-white shadow-sm hover:bg-slate-700"
  OUTLINE_BUTTON_CLASS = "inline-flex items-center gap-1.5 rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm font-medium text-slate-700 shadow-sm hover:bg-slate-50"
  TABLE_CARD_CLASS = "relative overflow-x-auto rounded-lg border border-slate-200 bg-white shadow-sm"
  TABLE_HEAD_CLASS = "border-b border-slate-200 bg-slate-50 text-slate-600"
  SUBTITLE_CLASS = "mt-1 text-sm text-slate-500"
  TOOLBAR_CLASS = "flex flex-wrap items-center gap-2"
  TAB_CURRENT_CLASS = "bg-slate-900 text-white"
  TAB_IDLE_CLASS = "text-slate-600 hover:bg-slate-100 hover:text-slate-900"
  # What narrows or sets beside the period, such as a comparison: quieter
  # than the period, which leads, and filled in while it's in effect, so
  # what shapes the figures shows at a glance.
  CHIP_CLASS = "group inline-flex h-8 items-center gap-1.5 rounded-md border px-2 text-sm hover:bg-slate-50 sm:px-2.5 hover:text-slate-900 aria-expanded:bg-slate-50"
  CHIP_IDLE_CLASS = "border-slate-200 bg-white text-slate-600"
  CHIP_SET_CLASS = "border-slate-300 bg-slate-100 font-medium text-slate-900"
  FIELD_LABEL_CLASS = "mb-1 block text-sm font-medium text-slate-700"
  FIELD_INPUT_CLASS = "block w-full rounded-md border border-slate-300 px-3 py-2 text-sm shadow-sm focus:border-slate-500 focus:outline-none focus:ring-1 focus:ring-slate-500"

  def empty_note_class = EMPTY_NOTE_CLASS

  def footnote_class = FOOTNOTE_CLASS

  def lead_note_class = LEAD_NOTE_CLASS

  def card_footer_class = CARD_FOOTER_CLASS

  def page_title_class = PAGE_TITLE_CLASS

  def page_header_class = PAGE_HEADER_CLASS

  def split_grid_class = SPLIT_GRID_CLASS

  def primary_button_class = PRIMARY_BUTTON_CLASS

  def outline_button_class = OUTLINE_BUTTON_CLASS

  def table_card_class = TABLE_CARD_CLASS

  def table_head_class = TABLE_HEAD_CLASS

  def subtitle_class = SUBTITLE_CLASS

  def toolbar_class = TOOLBAR_CLASS

  def tab_state_class(current) = current ? TAB_CURRENT_CLASS : TAB_IDLE_CLASS

  def field_label_class = FIELD_LABEL_CLASS

  def field_input_class = FIELD_INPUT_CLASS

  def chip_class(set) = "#{CHIP_CLASS} #{set ? CHIP_SET_CLASS : CHIP_IDLE_CLASS}"
end
