# encoding: UTF-8

module Mixpanel
  # Every figure over a period, worked out from the stored sessions and
  # events. Read into memory rather than grouped in the database: at the
  # blog's traffic a year is a few thousand sessions, and most figures need
  # a session's pages or a visitor's other sessions, which a grouping can't
  # reach. Bots and likely bots are left out of every figure; they're counted on their own.
  class Report
    # Below this many views a rate is mostly noise.
    MIN_VIEWS = 10
    # Far enough down to have read the piece, short of the footer and
    # related links that many never scroll past.
    READ_THROUGH_PERCENT = 90
    SCROLL_MILESTONES = [25, 50, 75, 90, 100].freeze
    # Upper bounds, so the buckets read in order of time spent.
    DWELL_BUCKETS = {
      10 => "<10s",
      30 => "10-30s",
      60 => "30-60s",
      180 => "60-180s",
      Float::INFINITY => "180s+"
    }.freeze
    # Below this a reader can't have taken anything in: a misclick or an
    # instant back.
    DWELL_MIN_SECONDS = 3
    # Only these have prose, so reading figures would mean nothing elsewhere.
    ENTRY_GROUPS = %w[post tutorial snippet].freeze
    RETENTION_WEEKS = 8

    Row = Struct.new(
      :key,
      :sessions,
      :visitors,
      :engaged,
      :page_views,
      :engaged_seconds,
      :goals,
      :bounces,
      keyword_init: true
    ) do
      def engagement_rate = (engaged.fdiv(sessions) if sessions.positive?)
      def bounce_rate = (bounces.fdiv(sessions) if sessions.positive?)
      def goal_rate = (goals.fdiv(sessions) if sessions.positive?)
      def pages_per_session = (page_views.fdiv(sessions) if sessions.positive?)
      def seconds_per_session = (engaged_seconds.fdiv(sessions) if sessions.positive?)
    end

    PageRow = Struct.new(
      :path,
      :title,
      :content_group,
      :views,
      :visitors,
      :sessions,
      :entrances,
      :exits,
      :engaged_views,
      :engaged_seconds,
      :scroll_sum,
      :read_through,
      :scroll_reached,
      :headings,
      keyword_init: true
    ) do
      def seconds_per_view = (engaged_seconds.fdiv(engaged_views) if engaged_views.positive?)
      def mean_scroll = (scroll_sum.fdiv(engaged_views) if engaged_views.positive?)
      def read_through_rate = (read_through.fdiv(engaged_views) if engaged_views.positive?)
      def exit_rate = (exits.fdiv(views) if views.positive?)
      def reached_share(percent) = (scroll_reached[percent].to_i.fdiv(engaged_views) if engaged_views.positive?)
    end

    Issue = Struct.new(
      :kind,
      :path,
      :target,
      :count,
      :sessions,
      :visitors,
      :replays,
      keyword_init: true
    )
    Vital = Struct.new(:metric, :count, :p75, :ratings, keyword_init: true) do
      def share(rating) = (ratings[rating].to_i.fdiv(count) if count.positive?)
      def rating
        return if count.zero?

        ratings.max_by { |_, total| total }&.first
      end
    end
    Cohort = Struct.new(:week, :visitors, :returned, keyword_init: true) do
      def retention(offset) = (returned[offset].fdiv(visitors) if returned.key?(offset) && visitors.positive?)
    end
    Term = Struct.new(
      :term,
      :searches,
      :sessions,
      :not_found,
      :results,
      keyword_init: true
    ) do
      def not_found_share = (not_found.fdiv(searches) if searches.positive?)
    end

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?
      Event.exists?
    end

    # Nil before anything was stored for the period compared with, so a
    # first month doesn't read as a jump from nothing.
    def previous
      return @previous if defined?(@previous)

      @previous = (Report.new(period.previous) if period.compare? && Event.where(:date.lte => period.previous.to).exists?)
    end

    def dates
      (period.from..period.to).to_a
    end

    def days_synced
      @days_synced ||= Event.synced_dates(period)
    end

    def sessions
      @sessions ||= period.apply(Session.human).order(started_at: :asc).to_a
    end

    def bot_sessions
      @bot_sessions ||= period.apply(Session).where(bot: true).count
    end

    def likely_bot_sessions
      @likely_bot_sessions ||= period.apply(Session.likely_bots).pluck(:bot_sign).tally.sort_by do |sign, count|
        [-count, sign]
      end.to_h
    end

    def bot_events
      @bot_events ||= period.apply(Event).where(bot: true).count
    end

    def totals
      @totals ||= row(nil, sessions)
    end

    def visitors
      totals.visitors
    end

    def page_views
      totals.page_views
    end

    def returning_visitors
      sessions.select(&:returning?).map(&:visitor_id).uniq.size
    end

    def returning_share
      returning_visitors.fdiv(visitors) if visitors.positive?
    end

    # Nil on days not synced, so a gap in the import isn't drawn as no visits.
    def daily(measure)
      by_date = sessions.group_by(&:date)
      dates.map do |date|
        next unless days_synced.include?(date)

        day = by_date.fetch(date, [])
        case measure
        when :sessions then day.size
        when :visitors then day.map(&:visitor_id).uniq.size
        when :page_views then day.sum(&:page_views)
        when :first_visit_page_views then day.reject(&:returning?).sum(&:page_views)
        when :returning_page_views then day.select(&:returning?).sum(&:page_views)
        when :engaged then day.count(&:engaged)
        when :goals then day.count { |session| session.goals.any? }
        when :engaged_seconds then day.sum(&:engaged_seconds)
        end
      end
    end

    # A table can list only some sessions, as campaigns do the tagged ones, and
    # a total over all of them wouldn't match its rows.
    def total(&keep)
      keep ? row("Total", sessions.select(&keep)) : totals
    end

    def breakdown(field, limit: nil, &key)
      key ||= ->(session) { session[field].presence }
      rows = sessions.group_by { |session| key.(session) || "(none)" }.map do |value, group|
        row(value, group)
      end
      rows = rows.sort_by { |item| [-item.sessions, item.key.to_s] }
      limit ? rows.first(limit) : rows
    end

    def referrers(limit: 20)
      breakdown(:referring_domain, limit: limit) do |session|
        session.referring_domain&.delete_prefix("www.")
      end
    end

    def campaigns(limit: 20)
      tagged = sessions.select { |session| session.utm.present? }
      tagged.group_by do |session|
        session.utm.values_at("source", "medium", "campaign").map do |value|
          value.presence || "—"
        end.join(" / ")
      end
        .map { |value, group| row(value, group) }.sort_by do |item|
          -item.sessions
        end.then { |rows| limit ? rows.first(limit) : rows }
    end

    def ai_assistants
      breakdown(:referring_domain) { |session| AiAssistants.of(session) }
        .reject { |item| item.key == "(none)" }
    end

    def by_hour
      counts = sessions.group_by do |session|
        session.started_at.in_time_zone.hour
      end.transform_values(&:size)
      (0..23).map { |hour| [hour, counts.fetch(hour, 0)] }
    end

    def by_weekday
      counts = sessions.group_by do |session|
        session.started_at.in_time_zone.wday
      end.transform_values(&:size)
      [1, 2, 3, 4, 5, 6, 0].map do |day|
        [Date::ABBR_DAYNAMES[day], counts.fetch(day, 0)]
      end
    end

    def conversions
      Session::CONVERSIONS.map do |key, (label, _)|
        converted = sessions.select do |session|
          session.conversions.include?(key)
        end
        [key, label, converted.size, converted.map(&:visitor_id).uniq.size]
      end
    end

    # So the routes readers take through the blog can be seen.
    def paths(limit: 15, length: 4)
      sessions.map do |session|
        session.pages.reject { |page| page["unviewed"] }.map do |page|
          page["path"]
        end.chunk_while { |a, b| a == b }.map(&:first).first(length)
      end
        .select { |path| path.size > 1 }.tally.sort_by do |path, count|
          [-count, path.size]
        end.then { |routes| limit ? routes.first(limit) : routes }
    end

    def pages
      @pages ||= begin
        rows = Hash.new do |hash, path|
          hash[path] = PageRow.new(
            path: path,
            views: 0,
            visitors: Set.new,
            sessions: Set.new,
            entrances: 0,
            exits: 0,
            engaged_views: 0,
            engaged_seconds: 0,
            scroll_sum: 0,
            read_through: 0,
            scroll_reached: Hash.new(0),
            headings: Hash.new(0)
          )
        end
        sessions.each do |session|
          viewed = session.pages.reject { |page| page["unviewed"] }
          viewed.each_with_index do |page, index|
            item = rows[page["path"]]
            item.title ||= page["title"]
            item.content_group ||= page["content_group"]
            item.views += 1
            item.visitors << session.visitor_id
            item.sessions << session.id
            item.entrances += 1 if index.zero?
            item.exits += 1 if index == viewed.size - 1
            seconds = page["engaged_seconds"].to_i
            scroll = page["max_scroll_percent"].to_i
            next if seconds.zero? && scroll.zero?

            item.engaged_views += 1
            item.engaged_seconds += seconds
            item.scroll_sum += scroll
            item.read_through += 1 if scroll >= READ_THROUGH_PERCENT
            SCROLL_MILESTONES.each do |percent|
              item.scroll_reached[percent] += 1 if scroll >= percent
            end
            if page["last_heading"].present? && scroll < READ_THROUGH_PERCENT
              item.headings[page["last_heading"]] += 1
            end
          end
        end
        rows.values.each do |item|
          item.visitors = item.visitors.size
          item.sessions = item.sessions.size
        end
        rows.values.sort_by { |item| [-item.views, item.path] }
      end
    end

    def page(path)
      pages.find { |item| item.path == path }
    end

    # The pages kept, or all, as one row for a table's Total: a reader of several is one visitor, and the rates come
    # from the added-up counts rather than an average of each page's.
    def page_total(&keep)
      kept = keep ? pages.select(&keep) : pages
      paths = kept.to_set(&:path)
      readers = sessions.select do |session|
        session.pages.any? do |page|
          !page["unviewed"] && paths.include?(page["path"])
        end
      end
      sum = ->(field) { kept.sum(&field) }
      PageRow.new(
        path: "Total",
        views: sum.(:views),
        visitors: readers.map(&:visitor_id).uniq.size,
        sessions: readers.size,
        entrances: sum.(:entrances),
        exits: sum.(:exits),
        engaged_views: sum.(:engaged_views),
        engaged_seconds: sum.(:engaged_seconds),
        scroll_sum: sum.(:scroll_sum),
        read_through: sum.(:read_through),
        headings: {},
        scroll_reached: SCROLL_MILESTONES.to_h do |percent|
          [percent, kept.sum { |item| item.scroll_reached[percent] }]
        end
      )
    end

    def least_read(limit: 10)
      pages.select { |item| item.engaged_views >= MIN_VIEWS }.sort_by do |item|
        [item.read_through_rate, -item.views]
      end.first(limit)
    end

    def landing_pages(limit: 20)
      breakdown(:landing_path, limit: limit)
    end

    def exit_pages(limit: 20)
      breakdown(:exit_path, limit: limit)
    end

    # Over every return to the tab, since each page_leave carries only the
    # seconds since the one before.
    def dwell_buckets
      counts = sessions.flat_map(&:pages).filter_map do |page|
        seconds = page["engaged_seconds"].to_i
        if page["unviewed"] ||
          !ENTRY_GROUPS.include?(page["content_group"]) ||
          seconds < DWELL_MIN_SECONDS
          next
        end

        DWELL_BUCKETS.find { |limit, _| seconds < limit }.last
      end.tally
      DWELL_BUCKETS.values.map { |bucket| [bucket, counts.fetch(bucket, 0)] }
    end

    def events(*names)
      @events ||= {}
      @events[names] ||= begin
        scope = period.apply(Event.human)
        scope = scope.named(names) if names.any?
        scope.order(time: :asc).to_a
      end
    end

    def event_names
      @event_names ||= Event.collection.aggregate([
        {"$match" => period.apply(Event.human).selector},
        {
          "$group" => {
            "_id" => "$name",
            "count" => {"$sum" => 1},
            "sessions" => {"$addToSet" => "$session_id"},
            "visitors" => {"$addToSet" => "$device_id"}
          }
        },
        {
          "$project" => {
            "count" => 1,
            "sessions" => {"$size" => "$sessions"},
            "visitors" => {"$size" => "$visitors"}
          }
        },
        {"$sort" => {"count" => -1, "_id" => 1}}
      ]).map do |row|
        {
          name: row["_id"],
          count: row["count"],
          sessions: row["sessions"],
          visitors: row["visitors"]
        }
      end
    end

    # Counted afresh, as the rows' own figures can't be summed: a session or
    # visitor sending several of the events would count more than once.
    def event_totals(names = nil)
      scope = period.apply(Event.human)
      scope = scope.where(:name.in => names) if names
      row = Event.collection.aggregate([
        {"$match" => scope.selector},
        {
          "$group" => {
            "_id" => nil,
            "count" => {"$sum" => 1},
            "sessions" => {"$addToSet" => "$session_id"},
            "visitors" => {"$addToSet" => "$device_id"}
          }
        },
        {
          "$project" => {
            "count" => 1,
            "sessions" => {"$size" => "$sessions"},
            "visitors" => {"$size" => "$visitors"}
          }
        }
      ]).first
      {
        count: row&.dig("count").to_i,
        sessions: row&.dig("sessions").to_i,
        visitors: row&.dig("visitors").to_i
      }
    end

    def event_properties(name)
      EventProperties.new(events(name))
    end

    def daily_events(name)
      by_date = events(name).group_by(&:date).transform_values(&:size)
      dates.map { |date| by_date.fetch(date, 0) if days_synced.include?(date) }
    end

    def counted(names, by:, limit: 20)
      events(*Array(names)).group_by do |event|
        Array(by).map { |key| event.prop(key) || event[key] }.map do |value|
          value.presence || "—"
        end.join(" · ")
      end
        .map do |value, list|
          [value, list.size, list.filter_map(&:session_id).uniq.size]
        end.sort_by { |value, count, _| [-count, value] }
        .then { |rows| limit ? rows.first(limit) : rows }
    end

    # A session doing several values is one session, so a Total row can't add up the rows' sessions.
    def counted_total(names)
      list = events(*Array(names))
      [list.size, list.filter_map(&:session_id).uniq.size]
    end

    # Narrowed step by step, as a session that skipped one would otherwise make
    # a later step look bigger than the one before.
    def reading_funnel
      steps = {
        "Visited" => ->(session, _) { true },
        "Opened an entry" => ->(session, _) { session.entries_opened.positive? },
        "Read half of one" => ->(_, names) { names.include?("depth_50") },
        "Read one to the end" => ->(_, names) {
          names.include?("depth_100") || names.include?("depth_90")
        },
        "Saw the newsletter form" => ->(_, names) {
          names.include?("newsletter_form_seen")
        },
        "Subscribed" => ->(session, _) {
          session.conversions.include?("newsletter")
        }
      }
      did = session_event_names
      remaining = sessions
      steps.map do |label, test|
        remaining = remaining.select do |session|
          test.(session, did.fetch(session.id, Set.new))
        end
        [label, remaining.size]
      end
    end

    def form_steps(form)
      names = %w[seen focused started submitted error].map do |step|
        "#{form}_form_#{step}"
      end
      did = session_event_names
      names.map do |name|
        [
          name.delete_prefix("#{form}_form_").humanize,
          sessions.count do |session|
            did.fetch(session.id, Set.new).include?(name)
          end
        ]
      end
    end

    def form_errors(form, limit: 10)
      counted("#{form}_form_error", by: :error_message, limit: limit)
    end

    def forms_by_source(form, limit: 20)
      %w[seen submitted].map do |step|
        [
          step,
          counted("#{form}_form_#{step}", by: :form_source, limit: limit).to_h do |value, count, _|
            [value, count]
          end
        ]
      end.to_h
    end

    def time_to_submit
      seconds = events("contact_form_submitted").filter_map do |event|
        event.prop(:time_to_submit_seconds)&.to_i
      end
      seconds.sum.fdiv(seconds.size) if seconds.any?
    end

    def goal_sources
      breakdown(:source).select { |item| item.goals.positive? }.sort_by do |item|
        -item.goals
      end
    end

    def goal_landing_pages(limit: 15)
      breakdown(:landing_path).select { |item| item.goals.positive? }.sort_by do |item|
        -item.goals
      end.then { |rows| limit ? rows.first(limit) : rows }
    end

    # So the pages that win subscribers can be told from the most read ones.
    def subscriber_reads(limit: 15)
      sessions.select { |session| session.conversions.include?("newsletter") }
        .flat_map do |session|
          session.pages.reject { |page| page["unviewed"] }.map do |page|
            page["path"]
          end.uniq
        end
        .tally.sort_by { |path, count| [-count, path] }.then do |rows|
          limit ? rows.first(limit) : rows
        end
    end

    # By the week of the first ever session, not the first in the period, or
    # readers from before it would pass for new ones.
    def cohorts
      @cohorts ||= begin
        last = period.to.beginning_of_week
        first = last - (RETENTION_WEEKS - 1).weeks
        visits = narrow(Session.human.where(:started_at.gte => first.beginning_of_day, :started_at.lte => period.to.end_of_day))
          .only(:device_id, :started_at, :number).to_a
        starters = visits.select { |session| session.number == 1 }.group_by do |session|
          session.started_at.to_date.beginning_of_week
        end
        weeks_by_device = visits.group_by(&:device_id).transform_values do |list|
          list.map { |session| session.started_at.to_date.beginning_of_week }.to_set
        end
        (0...RETENTION_WEEKS).map do |index|
          week = first + index.weeks
          devices = starters.fetch(week, []).map(&:device_id).uniq
          returned = (1..(RETENTION_WEEKS - 1 - index)).to_h do |offset|
            [
              offset,
              devices.count do |device|
                weeks_by_device[device].include?(week + offset.weeks)
              end
            ]
          end
          Cohort.new(week: week, visitors: devices.size, returned: returned)
        end
      end
    end

    # How many of the period's days each visitor came on, which says more of
    # a blog's loyal readers than a daily active count.
    def stickiness
      sessions.group_by(&:visitor_id).transform_values do |list|
        list.map(&:date).uniq.size
      end.values.tally.sort
    end

    def search_terms
      @search_terms ||= events("view_search_results", "search_no_results")
        .group_by { |event| event.prop(:search_term).to_s.strip.downcase }.reject do |term, _|
          term.empty?
        end
        .map { |term, list| searched(term, list) }.sort_by do |term|
          [-term.searches, term.term]
        end
    end

    # Every term's searches together, so a session searching several terms is counted once and the mean results
    # are over every search rather than a mean of the terms' means.
    def search_total
      @search_total ||= searched(
        "Total",
        events("view_search_results", "search_no_results").reject do |event|
          event.prop(:search_term).to_s.strip.empty?
        end
      )
    end

    def searches
      search_terms.sum(&:searches)
    end

    def not_found_share
      searches.positive? ? search_terms.sum(&:not_found).fdiv(searches) : nil
    end

    # Dates are filtered here rather than by the caller, so days set against
    # the rest of the period are read exactly as the Web Vitals page reads
    # them, and the two can't disagree on what a p75 is.
    def vitals(path: nil, device: nil, dates: nil)
      list = events(*Event::WEB_VITALS)
      list = list.select { |event| event.path == path } if path
      list = list.select { |event| event.device == device } if device
      list = list.select { |event| dates.include?(event.date) } if dates
      by_metric = list.group_by(&:name)
      Event::WEB_VITALS.map do |metric|
        values = by_metric.fetch(metric, []).filter_map do |event|
          event.prop(:metric_value)&.to_f
        end
        Vital.new(
          metric: metric,
          count: values.size,
          p75: percentile(values, 75),
          ratings: by_metric.fetch(metric, []).filter_map do |event|
            event.prop(:metric_rating)
          end.tally
        )
      end
    end

    # p75 of a metric on each page, worst first, as Google judges a page.
    def vital_pages(metric, limit: 15)
      events(metric).group_by(&:path).filter_map do |path, list|
        values = list.filter_map { |event| event.prop(:metric_value)&.to_f }
        next if path.blank? || values.size < 3

        [path, values.size, percentile(values, 75)]
      end.sort_by { |_, _, p75| -p75 }.then do |rows|
        limit ? rows.first(limit) : rows
      end
    end

    def vital_devices
      %w[desktop mobile tablet].filter_map do |device|
        list = vitals(device: device)
        [device, list] if list.any? { |vital| vital.count.positive? }
      end
    end

    def issues(kind)
      name = {
        "rage_click" => Event::RAGE_CLICK,
        "dead_click" => Event::DEAD_CLICK,
        "js_error" => Event::JS_ERROR
      }.fetch(kind)
      events(name).group_by do |event|
        [event.path || "(unknown)", kind == "js_error" ? error_target(event) : (event.prop(:element) || "element")]
      end
        .map do |(path, target), list|
          Issue.new(
            kind: kind,
            path: path,
            target: target,
            count: list.size,
            sessions: list.filter_map(&:session_id).uniq,
            visitors: list.map(&:device_id).uniq.size,
            replays: list.filter_map do |event|
              [event.replay_id, event.distinct_id, event.time] if event.replay_id
            end.uniq(&:first).first(3)
          )
        end.sort_by { |issue| [-issue.count, issue.path] }
    end

    def issue_counts
      {
        "rage_click" => events(Event::RAGE_CLICK).size,
        "dead_click" => events(Event::DEAD_CLICK).size,
        "js_error" => events(Event::JS_ERROR).size
      }
    end

    # A visitor running into one kind on several pages is counted once, as the rows' visitors can't be summed.
    def issue_total(kind)
      list = events({
        "rage_click" => Event::RAGE_CLICK,
        "dead_click" => Event::DEAD_CLICK,
        "js_error" => Event::JS_ERROR
      }.fetch(kind))
      Issue.new(
        kind: kind,
        target: "Total",
        count: list.size,
        sessions: list.filter_map(&:session_id).uniq,
        visitors: list.map(&:device_id).uniq.size
      )
    end

    def preferences
      {
        "Theme picked" => breakdown(:theme),
        "System colour scheme" => breakdown(:prefers_dark) do |session|
          {true => "dark", false => "light"}[session.prefers_dark]
        end,
        "Motion" => breakdown(:prefers_reduced_motion) do |session|
          {true => "reduce", false => "no preference"}[session.prefers_reduced_motion]
        end,
        "Cookie answer" => breakdown(:consent_status)
      }
    end

    def to_csv
      CSV.generate do |csv|
        csv << ["Date", "Visitors", "Sessions", "Page views", "Engaged sessions", "Goal sessions", "Engaged seconds"]
        measures = %i[visitors sessions page_views engaged goals engaged_seconds].map do |measure|
          daily(measure)
        end
        dates.each_with_index do |date, index|
          csv << [date.iso8601, *measures.map { |values| values[index] }] if period.covers?(date)
        end
      end
    end

    private

    # So a report on one country can keep only its own.
    def narrow(scope)
      scope
    end

    def row(key, group)
      Row.new(
        key: key,
        sessions: group.size,
        visitors: group.map(&:visitor_id).uniq.size,
        engaged: group.count(&:engaged),
        page_views: group.sum(&:page_views),
        engaged_seconds: group.sum(&:engaged_seconds),
        goals: group.count { |session| session.goals.any? },
        bounces: group.count(&:bounced?)
      )
    end

    # Scroll depths are named too, so a funnel step can be any of them.
    def session_event_names
      @session_event_names ||= events.each_with_object(Hash.new do |hash, id|
        hash[id] = Set.new
      end) do |event, did|
        next unless event.session_id

        did[event.session_id] << event.name
        did[event.session_id] << "depth_#{event.prop(:scroll_percent)}" if event.name == Event::SCROLL_DEPTH
      end
    end

    def searched(term, list)
      results = list.filter_map { |event| event.prop(:results_count)&.to_i }
      Term.new(
        term: term,
        searches: list.size,
        sessions: list.map(&:session_id).uniq.size,
        not_found: list.count { |event| event.name == "search_no_results" },
        results: (results.sum.fdiv(results.size) if results.any?)
      )
    end

    def error_target(event)
      message = event.prop(:error_message) || "(no message)"
      source = event.prop(:error_source)
      if source
        "#{message} (#{source.to_s.split("/").last}:#{event.prop(:error_line).to_i})"
      else
        message
      end
    end

    def percentile(values, rank)
      return if values.empty?

      sorted = values.sort
      sorted[((rank / 100.0) * (sorted.size - 1)).round]
    end
  end
end
