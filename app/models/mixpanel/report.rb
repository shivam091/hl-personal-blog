# encoding: UTF-8

module Mixpanel
  # Every figure over a period, worked out from the stored sessions and
  # events. Read into memory rather than grouped in the database: at the
  # blog's traffic a year is a few thousand sessions, and most figures need
  # a session's pages or a visitor's other sessions, which a grouping can't
  # reach. Bots are left out of every figure; they're counted on their own.
  class Report
    # Below this many views a rate is mostly noise.
    MIN_VIEWS = 10
    # Far enough down to have read the piece, short of the footer and
    # related links that many never scroll past.
    READ_THROUGH_PERCENT = 90
    SCROLL_MILESTONES = [25, 50, 75, 90, 100].freeze
    # Upper bounds, so the buckets read in order of time spent.
    DWELL_BUCKETS = {10 => "<10s", 30 => "10-30s", 60 => "30-60s", 180 => "60-180s", Float::INFINITY => "180s+"}.freeze
    # Below this a reader can't have taken anything in: a misclick or an
    # instant back.
    DWELL_MIN_SECONDS = 3
    # The pages with prose to read.
    ENTRY_GROUPS = %w[post tutorial snippet].freeze
    RETENTION_WEEKS = 8
    # Readers' own experience, as Google's thresholds rate it, so the two
    # pages of Web Vitals agree.
    VITAL_UNITS = {"LCP" => "ms", "INP" => "ms", "CLS" => ""}.freeze

    # One value of a breakdown, with every count a table here shows.
    Row = Struct.new(:key, :sessions, :visitors, :engaged, :page_views, :engaged_seconds, :goals, :bounces, keyword_init: true) do
      def engagement_rate = (engaged.fdiv(sessions) if sessions.positive?)
      def bounce_rate = (bounces.fdiv(sessions) if sessions.positive?)
      def goal_rate = (goals.fdiv(sessions) if sessions.positive?)
      def pages_per_session = (page_views.fdiv(sessions) if sessions.positive?)
      def seconds_per_session = (engaged_seconds.fdiv(sessions) if sessions.positive?)
    end

    PageRow = Struct.new(:path, :title, :content_group, :views, :visitors, :sessions, :entrances, :exits, :engaged_views,
      :engaged_seconds, :scroll_sum, :read_through, :scroll_reached, :headings, keyword_init: true) do
      def seconds_per_view = (engaged_seconds.fdiv(engaged_views) if engaged_views.positive?)
      def mean_scroll = (scroll_sum.fdiv(engaged_views) if engaged_views.positive?)
      def read_through_rate = (read_through.fdiv(engaged_views) if engaged_views.positive?)
      def exit_rate = (exits.fdiv(views) if views.positive?)
      def reached_share(percent) = (scroll_reached[percent].to_i.fdiv(engaged_views) if engaged_views.positive?)
    end

    Issue = Struct.new(:kind, :path, :target, :count, :sessions, :visitors, :replays, keyword_init: true)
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
    Term = Struct.new(:term, :searches, :sessions, :not_found, :results, keyword_init: true) do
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
      @days_synced ||= Event.where(date: period.from..period.to).distinct(:date).map(&:to_date).to_set
    end

    # ---- Sessions

    def sessions
      @sessions ||= Session.human.where(date: period.from..period.to).order(started_at: :asc).to_a
    end

    def bot_sessions
      @bot_sessions ||= Session.where(date: period.from..period.to, bot: true).count
    end

    def bot_events
      @bot_events ||= Event.where(date: period.from..period.to, bot: true).count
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

    # Of the period's visitors, those with a session before it or an
    # earlier one in it.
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

    # Every session's figures together, or those the block keeps, for a table's Total row: a table listing only
    # some sessions, as campaigns list the tagged ones, totals those alone.
    def total(&keep)
      keep ? row("Total", sessions.select(&keep)) : totals
    end

    def breakdown(field, limit: nil, &key)
      key ||= ->(session) { session[field].presence }
      rows = sessions.group_by { |session| key.(session) || "(none)" }.map { |value, group| row(value, group) }
      rows = rows.sort_by { |item| [-item.sessions, item.key.to_s] }
      limit ? rows.first(limit) : rows
    end

    # Where readers came from: the referring site, or the campaign that
    # tagged the link, or nothing for a typed or bookmarked visit.
    def referrers(limit: 20)
      breakdown(:referring_domain, limit: limit) { |session| session.referring_domain&.delete_prefix("www.") }
    end

    def campaigns(limit: 20)
      tagged = sessions.select { |session| session.utm.present? }
      tagged.group_by { |session| session.utm.values_at("source", "medium", "campaign").map { |value| value.presence || "—" }.join(" / ") }
        .map { |value, group| row(value, group) }.sort_by { |item| -item.sessions }.then { |rows| limit ? rows.first(limit) : rows }
    end

    def ai_assistants
      breakdown(:referring_domain) { |session| AiAssistants.of(session) }
        .reject { |item| item.key == "(none)" }
    end

    def by_hour
      counts = sessions.group_by { |session| session.started_at.in_time_zone.hour }.transform_values(&:size)
      (0..23).map { |hour| [hour, counts.fetch(hour, 0)] }
    end

    def by_weekday
      counts = sessions.group_by { |session| session.started_at.in_time_zone.wday }.transform_values(&:size)
      [1, 2, 3, 4, 5, 6, 0].map { |day| [Date::ABBR_DAYNAMES[day], counts.fetch(day, 0)] }
    end

    def conversions
      Session::CONVERSIONS.map do |key, (label, _)|
        converted = sessions.select { |session| session.conversions.include?(key) }
        [key, label, converted.size, converted.map(&:visitor_id).uniq.size]
      end
    end

    # A visit's pages in order, most common first, so the routes readers
    # take through the blog can be seen.
    def paths(limit: 15, length: 4)
      sessions.map { |session| session.pages.reject { |page| page["unviewed"] }.map { |page| page["path"] }.chunk_while { |a, b| a == b }.map(&:first).first(length) }
        .select { |path| path.size > 1 }.tally.sort_by { |path, count| [-count, path.size] }.then { |routes| limit ? routes.first(limit) : routes }
    end

    # ---- Pages

    def pages
      @pages ||= begin
        rows = Hash.new do |hash, path|
          hash[path] = PageRow.new(path: path, views: 0, visitors: Set.new, sessions: Set.new, entrances: 0, exits: 0, engaged_views: 0,
            engaged_seconds: 0, scroll_sum: 0, read_through: 0, scroll_reached: Hash.new(0), headings: Hash.new(0))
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
            SCROLL_MILESTONES.each { |percent| item.scroll_reached[percent] += 1 if scroll >= percent }
            item.headings[page["last_heading"]] += 1 if page["last_heading"].present? && scroll < READ_THROUGH_PERCENT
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
      readers = sessions.select { |session| session.pages.any? { |page| !page["unviewed"] && paths.include?(page["path"]) } }
      sum = ->(field) { kept.sum(&field) }
      PageRow.new(path: "Total", views: sum.(:views), visitors: readers.map(&:visitor_id).uniq.size, sessions: readers.size,
        entrances: sum.(:entrances), exits: sum.(:exits), engaged_views: sum.(:engaged_views), engaged_seconds: sum.(:engaged_seconds),
        scroll_sum: sum.(:scroll_sum), read_through: sum.(:read_through), headings: {},
        scroll_reached: SCROLL_MILESTONES.to_h { |percent| [percent, kept.sum { |item| item.scroll_reached[percent] }] })
    end

    def least_read(limit: 10)
      pages.select { |item| item.engaged_views >= MIN_VIEWS }.sort_by { |item| [item.read_through_rate, -item.views] }.first(limit)
    end

    def landing_pages(limit: 20)
      breakdown(:landing_path, limit: limit)
    end

    def exit_pages(limit: 20)
      breakdown(:exit_path, limit: limit)
    end

    # Each entry view by the active reading its page leaves add up to, over
    # every return to the tab rather than up to the first leave.
    def dwell_buckets
      counts = sessions.flat_map(&:pages).filter_map do |page|
        seconds = page["engaged_seconds"].to_i
        next if page["unviewed"] || !ENTRY_GROUPS.include?(page["content_group"]) || seconds < DWELL_MIN_SECONDS

        DWELL_BUCKETS.find { |limit, _| seconds < limit }.last
      end.tally
      DWELL_BUCKETS.values.map { |bucket| [bucket, counts.fetch(bucket, 0)] }
    end

    # ---- Events

    def events(*names)
      @events ||= {}
      @events[names] ||= begin
        scope = Event.human.where(date: period.from..period.to)
        scope = scope.named(names) if names.any?
        scope.order(time: :asc).to_a
      end
    end

    # Every event, the blog's own and Mixpanel's, by how often and by how
    # many sessions.
    def event_names
      @event_names ||= Event.collection.aggregate([
        {"$match" => Event.human.where(date: period.from..period.to).selector},
        {"$group" => {"_id" => "$name", "count" => {"$sum" => 1}, "sessions" => {"$addToSet" => "$session_id"}, "visitors" => {"$addToSet" => "$device_id"}}},
        {"$project" => {"count" => 1, "sessions" => {"$size" => "$sessions"}, "visitors" => {"$size" => "$visitors"}}},
        {"$sort" => {"count" => -1, "_id" => 1}}
      ]).map { |row| {name: row["_id"], count: row["count"], sessions: row["sessions"], visitors: row["visitors"]} }
    end

    # The events of those names together, or of every name, for a Total row: a session or visitor sending several
    # of them is counted once, as the rows' own figures can't be summed.
    def event_totals(names = nil)
      scope = Event.human.where(date: period.from..period.to)
      scope = scope.where(:name.in => names) if names
      row = Event.collection.aggregate([
        {"$match" => scope.selector},
        {"$group" => {"_id" => nil, "count" => {"$sum" => 1}, "sessions" => {"$addToSet" => "$session_id"}, "visitors" => {"$addToSet" => "$device_id"}}},
        {"$project" => {"count" => 1, "sessions" => {"$size" => "$sessions"}, "visitors" => {"$size" => "$visitors"}}}
      ]).first
      {count: row&.dig("count").to_i, sessions: row&.dig("sessions").to_i, visitors: row&.dig("visitors").to_i}
    end

    # Each property an event carried, by its commonest values. What a visit
    # came from and ran on is kept only on the events it opens with, so for
    # the rest it's read from their session.
    def event_properties(name, limit: 10)
      list = events(name)
      sessions = Session.where(:_id.in => list.filter_map(&:session_id).uniq).only(:browser, :theme, :source, :pages).index_by(&:id)
      from_session = {
        "browser" => ->(session, _) { session.browser },
        "theme" => ->(session, _) { session.theme },
        "initial_source" => ->(session, _) { session.source },
        "content_group" => ->(session, event) { session.pages.find { |page| page["path"] == event.path }&.dig("content_group") }
      }
      value = lambda do |event, key|
        own = event[key]
        session = sessions[event.session_id] if own.blank? && from_session.key?(key)
        session ? from_session[key].call(session, event) : own
      end
      common = %w[path page_type content_group country device browser theme consent_status initial_source]
      keys = list.flat_map { |event| event.props.keys }.uniq.sort
      top = ->(values) { values.tally.sort_by { |value, count| [-count, value] }.then { |pairs| limit ? pairs.first(limit) : pairs } }
      keys.map { |key| [key, top.(list.map { |event| event.prop(key).to_s.presence || "(none)" })] } +
        common.map { |key| [key, top.(list.map { |event| value.(event, key).to_s.presence || "(none)" })] }
    end

    def daily_events(name)
      by_date = events(name).group_by(&:date).transform_values(&:size)
      dates.map { |date| by_date.fetch(date, 0) if days_synced.include?(date) }
    end

    # Counted by a property, most first, with the sessions that did it.
    def counted(names, by:, limit: 20)
      events(*Array(names)).group_by { |event| Array(by).map { |key| event.prop(key) || event[key] }.map { |value| value.presence || "—" }.join(" · ") }
        .map { |value, list| [value, list.size, list.map(&:session_id).compact.uniq.size] }.sort_by { |value, count, _| [-count, value] }
        .then { |rows| limit ? rows.first(limit) : rows }
    end

    # The events counted's times and sessions over every value, for a Total row: a session doing several values is
    # one session, so the rows' sessions can't be added up.
    def counted_total(names)
      list = events(*Array(names))
      [list.size, list.map(&:session_id).compact.uniq.size]
    end

    # ---- Conversions

    # Each step counts the sessions that also took every step before it.
    def reading_funnel
      steps = {
        "Visited" => ->(session, _) { true },
        "Opened an entry" => ->(session, _) { session.entries_opened.positive? },
        "Read half of one" => ->(_, names) { names.include?("depth_50") },
        "Read one to the end" => ->(_, names) { names.include?("depth_100") || names.include?("depth_90") },
        "Saw the newsletter form" => ->(_, names) { names.include?("newsletter_form_seen") },
        "Subscribed" => ->(session, _) { session.conversions.include?("newsletter") }
      }
      did = session_event_names
      remaining = sessions
      steps.map do |label, test|
        remaining = remaining.select { |session| test.(session, did.fetch(session.id, Set.new)) }
        [label, remaining.size]
      end
    end

    def form_steps(form)
      names = %w[seen focused started submitted error].map { |step| "#{form}_form_#{step}" }
      did = session_event_names
      names.map { |name| [name.delete_prefix("#{form}_form_").humanize, sessions.count { |session| did.fetch(session.id, Set.new).include?(name) }] }
    end

    def form_errors(form, limit: 10)
      counted("#{form}_form_error", by: :error_message, limit: limit)
    end

    def forms_by_source(form, limit: 20)
      %w[seen submitted].map { |step| [step, counted("#{form}_form_#{step}", by: :form_source, limit: limit).to_h { |value, count, _| [value, count] }] }.to_h
    end

    def time_to_submit
      seconds = events("contact_form_submitted").filter_map { |event| event.prop(:time_to_submit_seconds)&.to_i }
      seconds.sum.fdiv(seconds.size) if seconds.any?
    end

    def goal_sources
      breakdown(:source).select { |item| item.goals.positive? }.sort_by { |item| -item.goals }
    end

    def goal_landing_pages(limit: 15)
      breakdown(:landing_path).select { |item| item.goals.positive? }.sort_by { |item| -item.goals }.then { |rows| limit ? rows.first(limit) : rows }
    end

    # What a subscriber read in the visit they subscribed in.
    def subscriber_reads(limit: 15)
      sessions.select { |session| session.conversions.include?("newsletter") }
        .flat_map { |session| session.pages.reject { |page| page["unviewed"] }.map { |page| page["path"] }.uniq }
        .tally.sort_by { |path, count| [-count, path] }.then { |rows| limit ? rows.first(limit) : rows }
    end

    # ---- Retention

    # Visitors by the week of their first ever session, and the share back
    # in each week after, up to the period's end.
    def cohorts
      @cohorts ||= begin
        last = period.to.beginning_of_week
        first = last - (RETENTION_WEEKS - 1).weeks
        visits = narrow(Session.human.where(:started_at.gte => first.beginning_of_day, :started_at.lte => period.to.end_of_day))
          .only(:device_id, :started_at, :number).to_a
        starters = visits.select { |session| session.number == 1 }.group_by { |session| session.started_at.to_date.beginning_of_week }
        weeks_by_device = visits.group_by(&:device_id).transform_values { |list| list.map { |session| session.started_at.to_date.beginning_of_week }.to_set }
        (0...RETENTION_WEEKS).map do |index|
          week = first + index.weeks
          devices = starters.fetch(week, []).map(&:device_id).uniq
          returned = (1..(RETENTION_WEEKS - 1 - index)).to_h do |offset|
            [offset, devices.count { |device| weeks_by_device[device].include?(week + offset.weeks) }]
          end
          Cohort.new(week: week, visitors: devices.size, returned: returned)
        end
      end
    end

    # How many of the period's days each visitor came on, which says more of
    # a blog's loyal readers than a daily active count.
    def stickiness
      sessions.group_by(&:visitor_id).transform_values { |list| list.map(&:date).uniq.size }.values.tally.sort
    end

    # ---- Search

    def search_terms
      @search_terms ||= events("view_search_results", "search_no_results")
        .group_by { |event| event.prop(:search_term).to_s.strip.downcase }.reject { |term, _| term.empty? }
        .map { |term, list| searched(term, list) }.sort_by { |term| [-term.searches, term.term] }
    end

    # Every term's searches together, so a session searching several terms is counted once and the mean results
    # are over every search rather than a mean of the terms' means.
    def search_total
      @search_total ||= searched("Total", events("view_search_results", "search_no_results").reject { |event| event.prop(:search_term).to_s.strip.empty? })
    end

    def searches
      search_terms.sum(&:searches)
    end

    def not_found_share
      searches.positive? ? search_terms.sum(&:not_found).fdiv(searches) : nil
    end

    # ---- Web Vitals

    def vitals(path: nil, device: nil)
      list = events(*Event::WEB_VITALS)
      list = list.select { |event| event.path == path } if path
      list = list.select { |event| event.device == device } if device
      by_metric = list.group_by(&:name)
      Event::WEB_VITALS.map do |metric|
        values = by_metric.fetch(metric, []).filter_map { |event| event.prop(:metric_value)&.to_f }
        Vital.new(metric: metric, count: values.size, p75: percentile(values, 75),
          ratings: by_metric.fetch(metric, []).map { |event| event.prop(:metric_rating) }.compact.tally)
      end
    end

    # p75 of a metric on each page, worst first, as Google judges a page.
    def vital_pages(metric, limit: 15)
      events(metric).group_by(&:path).filter_map do |path, list|
        values = list.filter_map { |event| event.prop(:metric_value)&.to_f }
        next if path.blank? || values.size < 3

        [path, values.size, percentile(values, 75)]
      end.sort_by { |_, _, p75| -p75 }.then { |rows| limit ? rows.first(limit) : rows }
    end

    def vital_devices
      %w[desktop mobile tablet].filter_map do |device|
        list = vitals(device: device)
        [device, list] if list.any? { |vital| vital.count.positive? }
      end
    end

    # ---- Issues

    def issues(kind)
      name = {"rage_click" => Event::RAGE_CLICK, "dead_click" => Event::DEAD_CLICK, "js_error" => Event::JS_ERROR}.fetch(kind)
      events(name).group_by { |event| [event.path || "(unknown)", kind == "js_error" ? error_target(event) : (event.prop(:element) || "element")] }
        .map do |(path, target), list|
          Issue.new(kind: kind, path: path, target: target, count: list.size, sessions: list.map(&:session_id).compact.uniq,
            visitors: list.map(&:device_id).uniq.size, replays: list.filter_map { |event| [event.replay_id, event.distinct_id, event.time] if event.replay_id }.uniq(&:first).first(3))
        end.sort_by { |issue| [-issue.count, issue.path] }
    end

    def issue_counts
      {"rage_click" => events(Event::RAGE_CLICK).size, "dead_click" => events(Event::DEAD_CLICK).size, "js_error" => events(Event::JS_ERROR).size}
    end

    # A visitor running into one kind on several pages is counted once, as the rows' visitors can't be summed.
    def issue_total(kind)
      list = events({"rage_click" => Event::RAGE_CLICK, "dead_click" => Event::DEAD_CLICK, "js_error" => Event::JS_ERROR}.fetch(kind))
      Issue.new(kind: kind, target: "Total", count: list.size, sessions: list.map(&:session_id).compact.uniq, visitors: list.map(&:device_id).uniq.size)
    end

    # ---- Audience

    def preferences
      {
        "Theme picked" => breakdown(:theme),
        "System colour scheme" => breakdown(:prefers_dark) { |session| {true => "dark", false => "light"}[session.prefers_dark] },
        "Motion" => breakdown(:prefers_reduced_motion) { |session| {true => "reduce", false => "no preference"}[session.prefers_reduced_motion] },
        "Cookie answer" => breakdown(:consent_status)
      }
    end

    def to_csv
      CSV.generate do |csv|
        csv << ["Date", "Visitors", "Sessions", "Page views", "Engaged sessions", "Goal sessions", "Engaged seconds"]
        measures = %i[visitors sessions page_views engaged goals engaged_seconds].map { |measure| daily(measure) }
        dates.each_with_index { |date, index| csv << [date.iso8601, *measures.map { |values| values[index] }] }
      end
    end

    private

    # Every session here; a report on one country keeps only its own.
    def narrow(scope)
      scope
    end

    def row(key, group)
      Row.new(key: key, sessions: group.size, visitors: group.map(&:visitor_id).uniq.size, engaged: group.count(&:engaged),
        page_views: group.sum(&:page_views), engaged_seconds: group.sum(&:engaged_seconds), goals: group.count { |session| session.goals.any? },
        bounces: group.count(&:bounced?))
    end

    # Event names each session sent, with scroll depths as depth_N, so a
    # funnel step can be any of them.
    def session_event_names
      @session_event_names ||= events.each_with_object(Hash.new { |hash, id| hash[id] = Set.new }) do |event, did|
        next unless event.session_id

        did[event.session_id] << event.name
        did[event.session_id] << "depth_#{event.prop(:scroll_percent)}" if event.name == Event::SCROLL_DEPTH
      end
    end

    def searched(term, list)
      results = list.filter_map { |event| event.prop(:results_count)&.to_i }
      Term.new(term: term, searches: list.size, sessions: list.map(&:session_id).uniq.size,
        not_found: list.count { |event| event.name == "search_no_results" }, results: (results.sum.fdiv(results.size) if results.any?))
    end

    def error_target(event)
      message = event.prop(:error_message) || "(no message)"
      source = event.prop(:error_source)
      source ? "#{message} (#{source.to_s.split("/").last}:#{event.prop(:error_line).to_i})" : message
    end

    def percentile(values, rank)
      return if values.empty?

      sorted = values.sort
      sorted[((rank / 100.0) * (sorted.size - 1)).round]
    end
  end
end
