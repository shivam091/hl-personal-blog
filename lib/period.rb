# encoding: UTF-8

# Daily figures only mean something over a span of days, so a report always
# covers one rather than being empty until dates are picked.
class Period
  # Months stop at 16 because Google keeps no more.
  PRESETS = [
    :today,
    1,
    7,
    28,
    :this_week,
    :this_month,
    :this_quarter,
    :last_quarter,
    :this_year,
    *[3, 6, 8, 12, 16].map { |months| :"last_#{months}_months" }
  ].freeze
  MONTHS = /\Alast_(\d+)_months\z/
  # The blog has no earlier data, so all time starts here.
  START = Date.new(2026, 6, 1)
  DEFAULT_DAYS = 28
  # A week back keeps weekends lined up with weekends; a year back takes out
  # seasonality; another country isolates the audience from the time.
  COMPARES = {
    "previous" => "Previous period",
    "week" => "Same period last week",
    "month" => "Same period last month",
    "year" => "Same period last year",
    "custom" => "Custom range",
    "country" => "Another country",
    "off" => "Off"
  }.freeze
  DEFAULT_COMPARE = "previous"
  WEEKENDS = "weekends"
  # An unfinished stretch's partial figures would read as a drop, and weekends
  # are quieter than the days between them.
  EXCLUDES = {
    "today" => "Today",
    "yesterday" => "Yesterday",
    "last_3_days" => "Last 3 days",
    "week" => "Current week",
    "month" => "Current month",
    "quarter" => "Current quarter",
    WEEKENDS => "Weekends"
  }.freeze
  # Apart from the rest, as it means nothing without its dates and so can't be
  # a page's default.
  CUSTOM_EXCLUDE = "custom"
  # Written into a link when a page excludes something by default, as
  # leaving exclude out would fall back to that.
  NO_EXCLUDE = "none"

  Days = Data.define(:from, :to)

  attr_reader :exclude, :picked_from, :picked_to, :from, :to, :default_days, :compare, :compare_country, :compare_from, :compare_to, :country,
    :default_preset, :default_compare, :default_exclude, :exclude_from, :exclude_to, :gap

  # A list's layout chooses what it opens on, so the defaults are passed in
  # rather than fixed; they're left out of links so URLs stay clean.
  def initialize(params, default_days: DEFAULT_DAYS, today: Date.current, countries: false, country: nil,
    default_preset: default_days, default_compare: DEFAULT_COMPARE, default_exclude: nil)
    @default_days = default_days
    @default_preset = default_preset
    @default_compare = default_compare
    @default_exclude = default_exclude
    @today = today
    @country = country
    @compare = params[:compare].presence_in(COMPARES.keys) || default_compare
    @compare_country = params[:vs].to_s.upcase if @compare == "country"
    # Only pages filtered by country can draw one's figures, and a country
    # has to be named to be compared with.
    if @compare == "country" &&
      !(countries && @compare_country&.match?(/\A[A-Z]{2}\z/))
      @compare = default_compare
    end
    @compare_country = nil unless @compare == "country"
    if @compare == "custom"
      @compare_from, @compare_to = parse(params[:vs_from]), parse(params[:vs_to])
      if @compare_from && @compare_to && @compare_from > @compare_to
        @compare_from, @compare_to = @compare_to, @compare_from
      end
    end
    # Both ends have to be picked to be compared with.
    if @compare == "custom" && !(@compare_from && @compare_to)
      @compare = default_compare
    end
    @to = parse(params[:to])
    @from = parse(params[:from])
    @from, @to = preset_range(default_preset) unless @from || @to
    @to ||= last_full_day
    @from ||= @to - (default_days - 1)
    @from, @to = @to, @from if @from > @to
    # The dates as picked name the period, in its URL and preset; the cut
    # ones are what it covers.
    @picked_from, @picked_to = @from, @to
    @exclude = if params[:exclude].to_s == NO_EXCLUDE
      nil
    else
      params[:exclude].presence_in([*EXCLUDES.keys, CUSTOM_EXCLUDE]) ||
        (default_exclude if params[:exclude].blank?)
    end
    if custom_exclude?
      @exclude_from, @exclude_to = [parse(params[:ex_from]), parse(params[:ex_to])].compact.minmax
      @exclude = default_exclude unless @exclude_from
    end
    @gap = read_gap
    @to = excluded_from - 1 if cut?
  end

  def custom_exclude?
    exclude == CUSTOM_EXCLUDE
  end

  def excluded_from(exclude = @exclude)
    case exclude
    when "today" then @today
    when "yesterday" then @today - 1
    when "last_3_days" then @today - 3
    when CUSTOM_EXCLUDE then exclude_from
    when "week" then @today.beginning_of_week
    when "month" then @today.beginning_of_month
    when "quarter" then @today.beginning_of_quarter
    end
  end

  # Cutting a period that lies wholly inside what's excluded would leave
  # nothing, and cutting at days that stop short of its end would lose the good
  # days after them.
  def cut?(exclude = @exclude)
    return false if exclude.nil? || exclude == WEEKENDS

    @picked_to >= excluded_from(exclude) &&
      excluded_to(exclude) >= @picked_to &&
      !leaves_nothing?(exclude)
  end

  def leaves_nothing?(exclude)
    return (picked_from..picked_to).all?(&:on_weekend?) if exclude == WEEKENDS

    @picked_from >= excluded_from(exclude) && excluded_to(exclude) >= @picked_to
  end

  def excludable?(exclude)
    return cut?(exclude) unless exclude == WEEKENDS

    (picked_from..picked_to).any?(&:on_weekend?) && !leaves_nothing?(exclude)
  end

  # A weekend at the end isn't cut off, as that would shift the weekdays
  # against the period compared with.
  def weekends_out?
    return @weekends_out if defined?(@weekends_out)

    @weekends_out = exclude == WEEKENDS && excludable?(exclude)
  end

  # So the days left out can be read beside the period's own.
  def excluded_days
    cut? ? Days.new(excluded_from, picked_to) : gap
  end

  # Not cut to the period, so a choice reads the same whatever dates are
  # picked; but yesterday would read as two days if today were always in it.
  def excludable_days(exclude)
    rolling = %w[yesterday last_3_days].include?(exclude) && picked_to < @today
    Days.new(excluded_from(exclude), rolling ? last_full_day : @today)
  end

  def broken?
    weekends_out? || !gap.nil?
  end

  def spans
    @spans ||= if broken?
      covered.slice_when { |day, after| after != day + 1 }.map do |run|
        run.first..run.last
      end
    else
      [from..to]
    end
  end

  def covers?(date)
    date.between?(from, to) && !left_out?(date)
  end

  # ISO days sort as dates, so they needn't be parsed to be compared.
  def covers_day?(day)
    @first_day ||= from.iso8601
    @last_day ||= to.iso8601
    return day.between?(@first_day, @last_day) unless broken?

    @covered_days ||= covered.to_set(&:iso8601)
    @covered_days.include?(day)
  end

  def covered
    @covered ||= (from..to).reject { |date| left_out?(date) }
  end

  # Left-out days keep a blank place, so a chart breaks there rather than
  # dropping to zero, and its values stay in line with its dates.
  def map_days
    (from..to).map { |date| yield date if covers?(date) }
  end

  # Cached figures are keyed on this, as a compared country's share its dates.
  def key
    [from, to, country, gap, weekends_out?]
  end

  # Mongo looks up named days about as fast as one range, where a year's
  # weekdays as fifty ranges take three times as long.
  def apply(scope, field = :date)
    broken? ? scope.where(field.in => covered) : scope.where(field => from..to)
  end

  # A time can't be looked up by its day, so ranges are the only way here.
  def apply_times(scope, field)
    ranges = spans.map do |span|
      span.begin.in_time_zone.beginning_of_day..span.end.in_time_zone.end_of_day
    end
    if ranges.one?
      scope.where(field => ranges.first)
    else
      scope.any_of(*ranges.map { |range| {field => range} })
    end
  end

  def apply_days(scope, field)
    if broken?
      scope.where(field.in => covered.map(&:iso8601))
    else
      scope.where(field => from.iso8601..to.iso8601)
    end
  end

  # Left-out days count, since it's how far the period reaches that decides
  # what it's compared with and how it's charted.
  def days
    (to - from).to_i + 1
  end

  # A chart needs it for every point, too often to work out afresh.
  def previous
    @previous ||= find_previous
  end

  class << self
    def months(preset)
      preset.to_s[MONTHS, 1].to_i
    end

    # Named as Google names it, so it reads the same as in Google's reports.
    def preset_label(preset)
      case preset
      when :today then "Today"
      when 1 then "Yesterday"
      when :this_week then "This week"
      when :this_month then "This month"
      when :this_quarter then "This quarter"
      when :last_quarter then "Last quarter"
      when :this_year then "This year"
      when :all_time then "All time"
      when MONTHS then "Last #{months(preset)} months"
      else "#{preset} days"
      end
    end
  end

  # By the dates as picked, so a preset keeps its name with its end cut off.
  def preset?(preset)
    [picked_from, picked_to] == preset_range(preset)
  end

  def custom?
    preset.nil?
  end

  def preset
    [*PRESETS, :all_time].find { |preset| preset?(preset) }
  end

  def previous_with(compare)
    Period.new(
      {
        from: from.iso8601,
        to: to.iso8601,
        compare: compare,
        vs_from: compare_from&.iso8601,
        vs_to: compare_to&.iso8601,
        **gap_query(from, to)
      },
      default_days: default_days,
      today: @today
    ).previous
  end

  def compare?
    compare != "off"
  end

  def year_on_year?
    compare == "year"
  end

  def week_on_week?
    compare == "week"
  end

  def month_on_month?
    compare == "month"
  end

  def compare_countries?
    compare == "country"
  end

  def compare_custom?
    compare == "custom"
  end

  # The default is left out so URLs stay clean.
  def query
    (preset?(default_preset) ? {} : {
      from: picked_from.iso8601,
      to: picked_to.iso8601
    }).merge(compare_query)
  end

  # What's left out as this page's default would open another page on its own,
  # so a link there leaves out that page's defaults instead.
  def query_for(default_preset: DEFAULT_DAYS, default_compare: DEFAULT_COMPARE, default_exclude: nil)
    dup.with_defaults(default_preset, default_compare, default_exclude).query
  end

  def preset_query(preset)
    return compare_query if preset == default_preset

    from, to = preset_range(preset)
    {from: from.iso8601, to: to.iso8601, **compare_query}
  end

  # Everything but the dates, so the comparison and what's excluded carry
  # over to whatever dates are picked next.
  def compare_query
    (exclude == default_exclude ? {} : {
      exclude: exclude_param(exclude),
      **exclude_dates
    }).merge(comparison_query)
  end

  # Left out for the page's default, so links to it stay clean.
  def exclude_param(key)
    key || NO_EXCLUDE unless key == default_exclude
  end

  # Cut to this period, they would no longer be left out of a longer one
  # picked next.
  def exclude_dates
    if custom_exclude?
      {ex_from: exclude_from.iso8601, ex_to: exclude_to.iso8601}
    else
      {}
    end
  end

  # Left out for the page's default, so links to it stay clean.
  def compare_param(key)
    key unless key == default_compare
  end

  def comparison_query
    return {} if compare == default_compare
    return {compare: compare, vs: compare_country} if compare_countries?
    if compare_custom?
      return {
        compare: compare,
        vs_from: compare_from.iso8601,
        vs_to: compare_to.iso8601
      }
    end

    {compare: compare}
  end

  # Today's figures are still coming in, so they would read as a drop against a full day.
  def last_full_day
    @today - 1
  end

  def to_s
    @name ||= country || [
      *[self, *gap].map do |days|
        if days.from == days.to
          I18n.l(days.from)
        else
          "#{I18n.l(days.from)} – #{I18n.l(days.to)}"
        end
      end,
      *("weekends" if weekends_out?)
    ].join(", except ")
  end

  protected

  def with_defaults(preset, compare, exclude)
    @default_preset, @default_compare, @default_exclude = preset, compare, exclude
    self
  end

  private

  # Calendar months, quarters and years differ in length, so counting days
  # back from a whole one would miss part of the one before or run past it.
  def find_previous
    return earlier(from, to, country: compare_country) if compare_countries?
    return earlier(compare_from, compare_to) if compare_custom?
    return earlier(from - 7, to - 7) if week_on_week?
    if year_on_year? || year_so_far?
      return earlier(from.prev_year, to.prev_year)
    end
    return earlier(month_back(from), month_back(to)) if month_on_month?
    # The days just before a week so far are last week's end, usually a weekend, so they aren't like for like.
    # A single day is still read against the day before, since on a Tuesday
    # the week so far is just yesterday, picked on its own or not.
    return earlier(from - 7, to - 7) if preset?(:this_week) && days > 1

    before = from - 1
    {
      beginning_of_year: :end_of_year,
      beginning_of_quarter: :end_of_quarter,
      beginning_of_month: :end_of_month
    }.each do |start, finish|
      if from == from.public_send(start) && to == from.public_send(finish)
        return earlier(before.public_send(start), before)
      end
    end

    # Otherwise a Monday would be read against the Sunday before it, and the
    # two periods could differ in how many weekdays they have.
    if exclude == WEEKENDS
      return earlier(from - days.ceildiv(7) * 7, to - days.ceildiv(7) * 7)
    end

    earlier(from - days, from - 1)
  end

  def left_out?(date)
    (weekends_out? && date.on_weekend?) ||
      (!gap.nil? && date.between?(gap.from, gap.to))
  end

  # Every other dated choice runs up to today, so only days of one's own can
  # leave good days after them.
  def read_gap
    return if !custom_exclude? || cut? || leaves_nothing?(exclude)

    first, last = [exclude_from, picked_from].max, [exclude_to, picked_to].min
    Days.new(first, last) if first <= last
  end

  def excluded_to(exclude)
    exclude == CUSTOM_EXCLUDE ? exclude_to : [@today, picked_to].max
  end

  def earlier(from, to, country: nil)
    Period.new(
      {from: from.iso8601, to: to.iso8601, **gap_query(from, to)},
      default_days: default_days,
      today: @today,
      country: country
    )
  end

  # In the same place, so as many days are set against each other. A period
  # with no weekend can still be compared with one that has.
  def gap_query(from, to)
    return {exclude: WEEKENDS} if exclude == WEEKENDS
    return {} unless gap

    first, last = from + (gap.from - self.from), from + (gap.to - self.from)
    if first > to
      {}
    else
      {
        exclude: CUSTOM_EXCLUDE,
        ex_from: first.iso8601,
        ex_to: [last, to].min.iso8601
      }
    end
  end

  # The year so far is set against the same days a year earlier, since the
  # stretch just before it is the end of the last year, not like for like. A
  # whole year is left to be compared with the one before.
  def year_so_far?
    preset?(:this_year) && to != to.end_of_year
  end

  # This week, month, quarter and year run to yesterday, so on their first day they're
  # still the ones just ended.
  def preset_range(preset)
    case preset
    when :today then [@today, @today]
    when :this_week then [last_full_day.beginning_of_week, last_full_day]
    when :this_month then [last_full_day.beginning_of_month, last_full_day]
    when :this_quarter then [last_full_day.beginning_of_quarter, last_full_day]
    when :this_year then [last_full_day.beginning_of_year, last_full_day]
    when :all_time then [START, last_full_day]
    when :last_quarter
      ended = last_full_day.beginning_of_quarter - 1
      [ended.beginning_of_quarter, ended]
    when MONTHS then [last_full_day.months_ago(self.class.months(preset)) + 1, last_full_day]
    else [last_full_day - (preset - 1), last_full_day]
    end
  end

  # A 31st has no match in a shorter month, so it falls back to that month's
  # last day, as does any month's last day, so 1–30 April is set against all
  # of March rather than leaving its 31st out.
  def month_back(date)
    date == date.end_of_month ? date.prev_month.end_of_month : date.prev_month
  end

  def parse(value)
    Date.iso8601(value) if value.present?
  rescue Date::Error
    nil
  end
end
