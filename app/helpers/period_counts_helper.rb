# encoding: UTF-8

module PeriodCountsHelper
  # Unique visitors are hashed per day and only summed all time, so a span
  # has no such figure to show.
  # Bots are dated by day, so they have a figure for a span too.
  VISITOR_COLUMNS = {
    true => %w[visitor_count unique_visitor_count engaged_count bot_count],
    false => %w[visitor_count engaged_count bot_count]
  }.freeze
  CELL_CLASS = "px-3 py-2 tabular-nums"

  def period_note(period, text)
    tag.p(text, class: "text-xs tabular-nums text-slate-500") unless period.all_time?
  end

  def period_countries(record, period)
    period.all_time? ? record.countries : record.countries_within(period)
  end

  def visitor_headers(period, sorting, keep:)
    safe_join(VISITOR_COLUMNS.fetch(period.all_time?).map do |column|
      sort_header(
        sorting,
        PageView.human_attribute_name(column),
        column,
        keep: keep,
        class: "px-3 py-2.5 font-semibold",
        title: (engaged_views_hint if column == "engaged_count")
      )
    end)
  end

  def engaged_views_since
    return @engaged_views_since if defined?(@engaged_views_since)

    @engaged_views_since = PageView.engaged_first_day
  end

  def engaged_views_hint
    "Views that stayed open for five seconds while a mouse, touch or keyboard was used" \
      "#{", counted since #{l(engaged_views_since)}" if engaged_views_since}. Views rising without these are most likely bots."
  end

  # Nil before counting began, as a zero would read as nobody reading.
  def engaged_view_count(page_view, period = nil)
    return unless engaged_views_since
    return page_view.engaged_count if period.nil? || period.all_time?

    page_view.engaged_within(period) if period.to >= engaged_views_since
  end

  def visitor_counts(page_view, period)
    if period.all_time?
      [page_view.visitor_count, page_view.unique_visitor_count, engaged_view_count(page_view, period), page_view.bot_count]
    else
      [page_view.views_within(period), engaged_view_count(page_view, period), page_view.bots_within(period)]
    end
  end

  # Each page against itself in the period compared with, so a page's own
  # rise or fall shows rather than only the list's. Fewer bot hits read as
  # better, as they aren't readers.
  def visitor_cells(page_view, period, previous: nil, engaged_before: true, bots_before: true)
    before = [page_view.views_within(previous), (page_view.engaged_within(previous) if engaged_before), (page_view.bots_within(previous) if bots_before)] if previous
    measures = [CompareHelper::MORE_IS_BETTER, CompareHelper::MORE_IS_BETTER, CompareHelper::LESS_IS_BETTER]
    safe_join(visitor_counts(page_view, period).each_with_index.map do |count, index|
      compared_cell(count, before&.[](index), measures[index])
    end)
  end

  # Above the rows, as on the reports, so each row is read against it.
  # Without earlier figures (previous nil) the period compared with is from
  # before anything was counted, so it says so rather than reading as all new.
  def list_total_row(counts, previous: nil, measures: [], after: 0)
    tag.tr(class: "bg-white text-slate-900") do
      safe_join([tag.td, tag.td, tag.th("Total", scope: "row", class: "px-3 py-2 text-left font-semibold"),
        *counts.each_with_index.map do |count, index|
          change = if !comparing? || count.nil? then nil
          elsif previous&.[](index) then row_change(count, previous[index], measures[index] || CompareHelper::MORE_IS_BETTER)
          else tag.span("No earlier data", class: "block basis-full text-xs font-normal text-slate-500")
          end
          tag.td(safe_join([tag.span(count ? number_with_delimiter(count) : "—", class: "font-semibold"), change].compact), class: "#{CELL_CLASS} whitespace-nowrap")
        end, *Array.new(after) { tag.td }])
    end
  end

  # The period compared with, beside the one shown, so the change under a
  # total says what it's against.
  def list_period_note(period, text)
    return if period.all_time?

    period_note(period, period.compare? ? "#{text} Compared with #{period.previous}." : text)
  end

  # Every column, the toggle and row number included, so the details span the row as a session's pages do.
  def page_view_details_colspan(period)
    VISITOR_COLUMNS.fetch(period.all_time?).size + 4
  end

  def like_count(page_like, period)
    period.all_time? ? page_like.like_count : page_like.likes_within(period)
  end

  def like_count_cell(page_like, period, previous: nil)
    compared_cell(like_count(page_like, period), (page_like.likes_within(previous) if previous), CompareHelper::MORE_IS_BETTER)
  end

  # No change shown without an earlier figure, so all time and a span
  # compared with days before counting began read as plain figures.
  def compared_cell(count, before, measure)
    return tag.td("—", class: [CELL_CLASS, "text-slate-500"]) if count.nil?

    change = row_change(count, before, measure) unless before.nil?
    tag.td(safe_join([number_with_delimiter(count), change].compact), class: [CELL_CLASS, ("whitespace-nowrap" if change)])
  end
end
