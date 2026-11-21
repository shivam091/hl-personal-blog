# encoding: UTF-8

require "csv"

module Mixpanel
  # Grouped in memory, as the rest of the Mixpanel report is, since sessions are built rather than stored by day.
  class Explore
    Metric = Struct.new(:field, :label, :format, :hint, keyword_init: true) do
      def measure
        CompareHelper::Measure.new(false, format)
      end
    end

    # A page view keeps its session, since who read it and whether it opened the visit are the session's to say.
    Unit = Struct.new(
      :date,
      :values,
      :session,
      :page,
      :index,
      :event,
      keyword_init: true
    )

    # The breakdown's own columns by key, then the figures, so a sort or a CSV reads either the same way.
    Row = Struct.new(:values, :figures, :keys, keyword_init: true) do
      def value(field)
        index = keys.index(field.to_sym)
        index ? values[index] : figures[field.to_sym]
      end
    end

    Breakdown = Struct.new(
      :key,
      :label,
      :keys,
      :headings,
      :family,
      :chart_field,
      :note,
      :values,
      keyword_init: true
    )

    SESSION_METRICS = [
      Metric.new(
        field: :views,
        label: "Views",
        format: :count,
        hint: "Pages opened in the sessions."
      ),
      Metric.new(
        field: :visitors,
        label: "Visitors",
        format: :count,
        hint: "Distinct devices, each counted once however many days they came."
      ),
      Metric.new(
        field: :views_per_visitor,
        label: "Views per visitor",
        format: :ratio
      ),
      Metric.new(
        field: :new_visitors,
        label: "New visitors",
        format: :count,
        hint: "Sessions that were a device's first visit."
      ),
      Metric.new(field: :sessions, label: "Sessions", format: :count),
      Metric.new(
        field: :engaged_sessions,
        label: "Engaged sessions",
        format: :count,
        hint: "Sessions with #{Session::ENGAGED_SECONDS} or more seconds of active reading, a second page, or anything worth counting done."
      ),
      Metric.new(
        field: :engagement_rate,
        label: "Engagement rate",
        format: :percent
      )
    ].freeze
    PAGE_METRICS = [
      Metric.new(field: :views, label: "Views", format: :count),
      Metric.new(field: :visitors, label: "Visitors", format: :count),
      Metric.new(
        field: :views_per_visitor,
        label: "Views per visitor",
        format: :ratio
      ),
      Metric.new(field: :sessions, label: "Sessions", format: :count),
      Metric.new(
        field: :entrances,
        label: "Entrances",
        format: :count,
        hint: "Views that opened a session."
      ),
      Metric.new(
        field: :seconds_per_view,
        label: "Reading per view",
        format: :duration,
        hint: "Active reading time over the views that were read at all, so a view left at once doesn't pull it down."
      )
    ].freeze
    EVENT_METRICS = [
      Metric.new(field: :event_count, label: "Event count", format: :count),
      Metric.new(field: :sessions, label: "Sessions", format: :count),
      Metric.new(field: :visitors, label: "Visitors", format: :count),
      Metric.new(
        field: :events_per_session,
        label: "Events per session",
        format: :ratio
      )
    ].freeze
    METRICS = {
      sessions: SESSION_METRICS,
      pages: PAGE_METRICS,
      events: EVENT_METRICS
    }.freeze

    # Blank and missing read as one, so a value Mixpanel left out isn't split across two rows.
    NONE = "(none)"

    BREAKDOWNS = [
      Breakdown.new(
        key: "device",
        label: "Device",
        keys: %i[device],
        headings: ["Device"],
        family: :sessions,
        chart_field: :views,
        values: ->(unit) { [unit.session.device] }
      ),
      Breakdown.new(
        key: "browser",
        label: "Browser · OS",
        keys: %i[browser os],
        headings: ["Browser", "Operating system"],
        family: :sessions,
        chart_field: :views,
        values: ->(unit) { [unit.session.browser, unit.session.os] }
      ),
      Breakdown.new(
        key: "country",
        label: "Country",
        keys: %i[country],
        headings: ["Country"],
        family: :sessions,
        chart_field: :views,
        values: ->(unit) { [unit.session.country] }
      ),
      Breakdown.new(
        key: "visitor-type",
        label: "Visitor type",
        keys: %i[visitor_type],
        headings: ["Visitor type"],
        family: :sessions,
        chart_field: :views,
        values: ->(unit) { [unit.session.returning? ? "returning" : "new"] }
      ),
      Breakdown.new(
        key: "page-path",
        label: "Page path",
        keys: %i[path],
        headings: ["Page path"],
        family: :pages,
        chart_field: :views,
        values: ->(unit) { [unit.page["path"]] }
      ),
      Breakdown.new(
        key: "page-title",
        label: "Page title",
        keys: %i[title],
        headings: ["Page title"],
        family: :pages,
        chart_field: :views,
        values: ->(unit) { [unit.page["title"]] }
      ),
      Breakdown.new(
        key: "event",
        label: "Event",
        keys: %i[name],
        headings: ["Event"],
        family: :events,
        chart_field: :event_count,
        values: ->(unit) { [unit.event[:name]] }
      ),
      # No values of its own, since a returning visitor's sessions all take their first visit's.
      Breakdown.new(
        key: "channel",
        label: "Channel · Source · Medium",
        keys: %i[channel source medium],
        headings: ["First channel", "First source", "First medium"],
        family: :sessions,
        chart_field: :new_visitors,
        values: nil,
        note: "Each visitor's sessions under the channel, site and medium of their first visit, even one before the period, as GA's first-user figures are."
      )
    ].index_by(&:key).freeze

    attr_reader :report, :breakdown

    def initialize(report, breakdown)
      @report = report
      @breakdown = breakdown
    end

    def metrics
      METRICS.fetch(breakdown.family)
    end

    def chart_metric
      metrics.find { |metric| metric.field == breakdown.chart_field }
    end

    # Nil without an earlier period holding data, so a first period's rows don't all read as new.
    def previous
      return @previous if defined?(@previous)

      @previous = (self.class.new(report.previous, breakdown) if report.previous)
    end

    def totals
      @totals ||= figures(units)
    end

    # By the charted figure whatever the table's sort, so the chart doesn't change with a click on a column.
    def rows
      @rows ||= units.group_by(&:values).map do |values, group|
        Row.new(values: values, figures: figures(group), keys: breakdown.keys)
      end
        .sort_by do |row|
          [-row.figures[breakdown.chart_field].to_f, row.values.map(&:to_s)]
        end
    end

    def row(values)
      rows_by_values[values]
    end

    # Ticked rows stay charted though they aren't the leading ones, since they were picked on purpose; one the
    # period lacks is left out, having nothing to draw.
    def chart(plotting)
      field = breakdown.chart_field
      charted =
        if plotting.rows then plotting.rows.filter_map { |values| row(values) }
        else rows.first(BreakdownChart::ROWS)
        end
      before = previous
      BreakdownChart.new(
        metric: chart_metric,
        plotting: plotting,
        dates: bucket_keys(report.period, plotting.by),
        total: bucketed(daily(nil, field), report.period, plotting.by),
        previous_total: (before.bucketed(before.daily(nil, field), before.report.period, plotting.by).first(bucket_count(plotting.by)) if before),
        previous_name: (report.period.previous.to_s if before),
        rows: charted.map do |row|
          BreakdownChart::Row.new(
            values: row.values,
            label: label(row.values),
            value: row.figures[field],
            daily: bucketed(daily(row.values, field), report.period, plotting.by),
            previous_value: (before.row(row.values)&.figures&.fetch(field) || 0 if before),
            previous_daily: (before.bucketed(before.daily(row.values, field), before.report.period, plotting.by).first(bucket_count(plotting.by)) if before)
          )
        end
      )
    end

    def label(values)
      values.map { |value| value || NONE }.join(" · ")
    end

    # Nil on a day not synced, so a gap in the import isn't drawn as no visits.
    def daily(values, field)
      by_date = (values ? units.select { |unit| unit.values == values } : units).group_by(&:date)
      report.dates.map do |date|
        figures(by_date.fetch(date, []))[field] if report.days_synced.include?(date)
      end
    end

    # A week or month without a synced day stays a gap, as a day does.
    def bucketed(values, period, by)
      dates = (period.from..period.to).to_a
      bucket = ChartGranularity::BUCKETS.fetch(by)
      dates.each_index.group_by { |index| bucket.(dates[index]) }.values.map do |indexes|
        values.values_at(*indexes).compact.then do |known|
          known.sum if known.any?
        end
      end
    end

    def to_csv
      CSV.generate do |csv|
        csv << [
          *breakdown.headings,
          *metrics.map do |metric|
            metric.format == :duration ? "#{metric.label} (s)" : metric.label
          end
        ]
        csv << [
          "Total",
          *Array.new(breakdown.keys.size - 1),
          *metrics.map { |metric| csv_value(totals[metric.field]) }
        ]
        rows.each do |row|
          csv << [
            *row.values.map { |value| value || NONE },
            *metrics.map { |metric| csv_value(row.figures[metric.field]) }
          ]
        end
      end
    end

    private

    def rows_by_values
      @rows_by_values ||= rows.index_by(&:values)
    end

    def bucket_keys(period, by)
      (period.from..period.to).map(&ChartGranularity::BUCKETS.fetch(by)).uniq
    end

    def bucket_count(by)
      bucket_keys(report.period, by).size
    end

    def csv_value(value)
      value.is_a?(Float) ? value.round(4) : value
    end

    def units
      @units ||= case breakdown.family
      when :sessions then session_units
      when :pages then page_units
      when :events then event_units
      end
    end

    def session_units
      first = first_sessions if breakdown.key == "channel"
      report.sessions.map do |session|
        values = if first
          channel(first.fetch(session.device_id, session))
        else
          breakdown.values.(Unit.new(session: session))
        end
        Unit.new(date: session.date, session: session, values: tidy(values))
      end
    end

    # The pages read, as the Pages tab counts them: a page left before it showed isn't a view.
    def page_units
      report.sessions.flat_map do |session|
        session.pages.reject { |page| page["unviewed"] }.each_with_index.map do |page, index|
          unit = Unit.new(
            date: session.date,
            session: session,
            page: page,
            index: index
          )
          unit.values = tidy(breakdown.values.(unit))
          unit
        end
      end
    end

    # Plucked, not loaded, since a period holds every scroll, click and vital the blog sends.
    def event_units
      report.period.apply(Event.human).pluck(:date, :name, :session_id, :device_id).map do |date, name, session_id, device_id|
        unit = Unit.new(
          date: date.to_date,
          event: {name: name, session_id: session_id, device_id: device_id}
        )
        unit.values = tidy(breakdown.values.(unit))
        unit
      end
    end

    def tidy(values)
      values.map { |value| value.to_s.presence }
    end

    # Looked up wherever it fell, as GA's first-user figures reach back before the period. A session without a device
    # id, or whose first is gone, keeps its own values, having nothing else to go by.
    def first_sessions
      returning = report.sessions.select(&:returning?).filter_map(&:device_id).uniq
      found = returning.each_slice(500).flat_map do |ids|
        Session.where(:device_id.in => ids, number: 1).only(:device_id, :source, :medium, :utm, :referring_domain).to_a
      end
      found.index_by(&:device_id)
    end

    # A tagged source before the referrer, since the link's own tag says where it was shared even when the referrer is hidden.
    def channel(session)
      utm = session.utm || {}
      [session.source, utm["source"].presence || session.referring_domain&.delete_prefix("www."), session.medium.presence || utm["medium"]]
    end

    def figures(group)
      case breakdown.family
      when :sessions then session_figures(group.map(&:session))
      when :pages then page_figures(group)
      when :events then event_figures(group.map(&:event))
      end
    end

    def session_figures(sessions)
      views = sessions.sum(&:page_views)
      visitors = sessions.map(&:visitor_id).uniq.size
      engaged = sessions.count(&:engaged)
      {
        views: views,
        visitors: visitors,
        views_per_visitor: ratio(views, visitors),
        new_visitors: sessions.count { |session| !session.returning? },
        sessions: sessions.size,
        engaged_sessions: engaged,
        engagement_rate: ratio(engaged, sessions.size)
      }
    end

    # Read as the Pages tab reads a view, so the two tabs agree on reading time.
    def page_figures(units)
      visitors = units.map { |unit| unit.session.visitor_id }.uniq.size
      read = units.select do |unit|
        unit.page["engaged_seconds"].to_i.positive? ||
          unit.page["max_scroll_percent"].to_i.positive?
      end
      {
        views: units.size,
        visitors: visitors,
        views_per_visitor: ratio(units.size, visitors),
        sessions: units.map { |unit| unit.session.id }.uniq.size,
        entrances: units.count { |unit| unit.index.zero? },
        seconds_per_view: ratio(
          read.sum { |unit| unit.page["engaged_seconds"].to_i },
          read.size
        )
      }
    end

    def event_figures(events)
      sessions = events.filter_map { |event| event[:session_id] }.uniq.size
      {
        event_count: events.size,
        sessions: sessions,
        visitors: events.filter_map { |event| event[:device_id] }.uniq.size,
        events_per_session: ratio(events.size, sessions)
      }
    end

    def ratio(part, whole)
      part.fdiv(whole) if whole.positive?
    end
  end
end
