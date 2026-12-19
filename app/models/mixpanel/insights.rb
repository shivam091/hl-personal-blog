# encoding: UTF-8

module Mixpanel
  # The lists are picked in one place so a limited and an unlimited read of
  # the same list choose rows the same way. Every figure follows the country
  # picked, since sessions and events each carry theirs.
  class Insights
    # Below this, a rate is mostly noise.
    MIN_VIEWS = 20
    MIN_SESSIONS = 20
    # Fewer pages than this, and one page swings a correlation either way.
    MIN_SPEED_PAGES = 5
    # Fewer readers' reports than this, and one slow visit sets a page's
    # load time.
    MIN_VITAL_REPORTS = 10
    NOT_SET = "(not set)"
    EXPORTS = {
      "changes" => "Page changes",
      "unengaging" => "Pages that don't hold readers",
      "read-through" => "Read-through",
      "stops" => "Where readers stop",
      "landing-pages" => "Landing pages that lose readers",
      "sites" => "Referring sites",
      "channels" => "Channels",
      "times" => "When readers come",
      "content-groups" => "Content types",
      "categories" => "Categories",
      "tags" => "Tags",
      "outbound" => "Outbound links"
    }.freeze
    CONTENT_GROUPINGS = {
      "content-groups" => :content_group,
      "categories" => :content_category,
      "tags" => :content_tags
    }.freeze
    TREND_FIELDS = %i[visitors views engagement_rate seconds_per_view read_through goals].freeze
    # Worst first, so what most needs looking into is read first.
    ISSUE_KINDS = {
      Event::JS_ERROR => "Script errors",
      Event::RAGE_CLICK => "Rage clicks",
      Event::DEAD_CLICK => "Dead clicks"
    }.freeze

    class CountryReport < Report
      attr_reader :country

      def initialize(period, country)
        super(period)
        @country = country
      end

      def sessions
        @sessions ||= narrow(period.apply(Session.human)).order(started_at: :asc).to_a
      end

      def events(*names)
        @events ||= {}
        @events[names] ||= begin
          scope = narrow(period.apply(Event.human))
          scope = scope.named(names) if names.any?
          scope.order(time: :asc).to_a
        end
      end

      private

      def narrow(scope)
        country ? scope.where(country: CountryCodes.criterion(country)) : scope
      end
    end

    PageChange = Struct.new(
      :page_path,
      :views,
      :previous_views,
      keyword_init: true
    ) do
      def change
        views - previous_views
      end

      # Nil for a page with no views before, so it reads as new rather
      # than as an endless rise.
      def growth
        change.fdiv(previous_views) if previous_views.positive?
      end
    end

    # Groups the pages' own figures, plus the sessions that saw any of them,
    # so a group's engagement isn't counted once per page.
    ContentGroup = Struct.new(
      :name,
      :pages,
      :views,
      :sessions,
      :engaged_sessions,
      :read_views,
      :engaged_seconds,
      :reads,
      keyword_init: true
    ) do
      def engagement_rate
        engaged_sessions.fdiv(sessions) if sessions.positive?
      end

      def seconds_per_read_view
        engaged_seconds.fdiv(read_views) if read_views.positive?
      end

      def read_rate
        reads.fdiv(read_views) if read_views.positive?
      end
    end

    SiteReferral = Struct.new(
      :host,
      :sessions,
      :previous_sessions,
      :engagement_rate,
      keyword_init: true
    ) do
      def new?
        previous_sessions.zero?
      end
    end

    Channel = Struct.new(
      :source,
      :sessions,
      :previous_sessions,
      :visitors,
      :new_visitors,
      :returning_visitors,
      :engagement_rate,
      :goals,
      keyword_init: true
    ) do
      def growth
        (sessions - previous_sessions).fdiv(previous_sessions) if previous_sessions&.positive?
      end
    end

    Stop = Struct.new(
      :page_path,
      :heading,
      :readers,
      :share,
      keyword_init: true
    )
    SubscriberReturns = Struct.new(
      :subscribers,
      :came_back,
      :return_days,
      keyword_init: true
    ) do
      def came_back_share = (came_back.fdiv(subscribers) if subscribers.positive?)
      def mean_return_days = (return_days.sum.fdiv(return_days.size) if return_days.any?)
    end
    SpeedPoint = Struct.new(
      :page_path,
      :views,
      :lcp_ms,
      :performance,
      :read_through,
      :source,
      keyword_init: true
    )
    OutboundLink = Struct.new(
      :url,
      :clicks,
      :readers,
      :pages,
      :check,
      keyword_init: true
    )
    OutboundPage = Struct.new(
      :page_path,
      :clicks,
      :views,
      keyword_init: true
    ) do
      # Clicks out per view, so a short page with a few links isn't
      # outranked by a long-read one on volume alone.
      def rate
        clicks.fdiv(views) if views.positive?
      end
    end

    attr_reader :period, :country

    def initialize(period, country: nil)
      @period = period
      @country = country
    end

    def any?
      Event.exists?
    end

    # A period from before the first sync would read as every page new; and
    # with no comparison asked for there's nothing to judge against.
    def previous?
      return @previous if defined?(@previous)

      @previous = period.compare? &&
                    (period.compare_countries? || Event.where(:date.lte => period.previous.from).exists?)
    end

    def report(within = period)
      @reports ||= {}
      @reports[within.key] ||= CountryReport.new(
        within,
        within.country || country
      )
    end

    def totals(within = period)
      report(within).totals
    end

    def previous_totals
      totals(period.previous) if previous?
    end

    def previous_page_views
      @previous_page_views ||= if previous?
        pages(period.previous).transform_values(&:views)
      else
        {}
      end
    end

    def previous_landing_sessions
      @previous_landing_sessions ||= if previous?
        landing_rows(period.previous).to_h { |row| [row.key, row.sessions] }
      else
        {}
      end
    end

    # Every page with views in either period, so one that lost all of them
    # still shows as falling.
    def page_changes
      @page_changes ||= begin
        now = pages.transform_values(&:views)
        before = previous_page_views
        (now.keys | before.keys).map do |path|
          PageChange.new(
            page_path: path,
            views: now.fetch(path, 0),
            previous_views: before.fetch(path, 0)
          )
        end
      end
    end

    def rising_pages(limit: 10)
      return [] unless previous?

      rows = page_changes.select { |row| row.change.positive? }.sort_by do |row|
        [-row.change, row.page_path]
      end
      rows.first(limit || rows.size)
    end

    def falling_pages(limit: 10)
      return [] unless previous?

      rows = page_changes.select { |row| row.change.negative? }.sort_by do |row|
        [row.change, row.page_path]
      end
      rows.first(limit || rows.size)
    end

    # Reading time per view whose reading was measured, as a view that sent
    # no page_leave says nothing about how long it was read.
    def site_seconds_per_view(within = period)
      read = pages(within).values.sum(&:engaged_views)
      pages(within).values.sum(&:engaged_seconds).fdiv(read) if read.positive?
    end

    def unengaging_pages(limit: 10)
      site = site_seconds_per_view
      return [] unless site

      rows = pages.values.select do |row|
        row.views >= MIN_VIEWS &&
          row.seconds_per_view &&
          row.seconds_per_view < site
      end
      rows = rows.sort_by { |row| [-row.views, row.path] }
      rows.first(limit || rows.size)
    end

    def read_through(limit: 10)
      rows = pages.values.select do |row|
        row.views >= MIN_VIEWS && row.engaged_views.positive?
      end
      rows = rows.sort_by do |row|
        [row.read_through_rate, -row.views, row.path]
      end
      rows.first(limit || rows.size)
    end

    def site_read_through(within = period)
      read = pages(within).values.sum(&:engaged_views)
      pages(within).values.sum(&:read_through).fdiv(read) if read.positive?
    end

    def scrolls?
      pages.values.any? { |row| row.engaged_views.positive? }
    end

    # The heading most readers who stopped short were last under, so the
    # section that loses them can be found.
    def top_stop(row)
      heading, readers = row.headings.max_by { |name, count| [count, name] }
      Stop.new(
        page_path: row.path,
        heading: heading,
        readers: readers,
        share: readers.fdiv(row.engaged_views)
      ) if heading
    end

    def stops(limit: nil)
      rows = pages.values.select do |row|
        row.views >= MIN_VIEWS && row.engaged_views.positive?
      end.flat_map do |row|
        row.headings.map do |heading, readers|
          Stop.new(
            page_path: row.path,
            heading: heading,
            readers: readers,
            share: readers.fdiv(row.engaged_views)
          )
        end
      end
      rows = rows.sort_by do |stop|
        [-stop.readers, stop.page_path, stop.heading]
      end
      rows.first(limit || rows.size)
    end

    def leaking_landing_pages(limit: 10)
      site_rate = totals.engagement_rate
      return [] unless site_rate

      rows = landing_rows.select do |row|
        row.sessions >= MIN_SESSIONS && row.engagement_rate < site_rate
      end
      rows = rows.sort_by { |row| [-row.sessions, row.key.to_s] }
      rows.first(limit || rows.size)
    end

    # By site rather than by page linked from, so one site's links read as
    # one source; the blog's own pages and direct visits aren't a site
    # sending readers.
    def referring_sites
      @referring_sites ||= begin
        before = if previous?
          referrer_rows(period.previous).to_h { |row| [row.key, row.sessions] }
        else
          {}
        end
        referrer_rows(period).map do |row|
          SiteReferral.new(
            host: row.key,
            sessions: row.sessions,
            previous_sessions: before.fetch(row.key, 0),
            engagement_rate: row.engagement_rate
          )
        end.sort_by { |row| [-row.sessions, row.host] }
      end
    end

    def new_referring_sites(limit: 10)
      return [] unless previous?

      rows = referring_sites.select(&:new?)
      rows.first(limit || rows.size)
    end

    # A new visitor is credited to the channel of their first ever visit,
    # since a later visit's channel didn't win them.
    def channels
      @channels ||= begin
        before = if previous?
          report(period.previous).breakdown(:source).to_h do |row|
            [row.key, row.sessions]
          end
        else
          {}
        end
        by_source = report.sessions.group_by do |session|
          session.source.presence || "(none)"
        end
        report.breakdown(:source).map do |row|
          list = by_source.fetch(row.key, [])
          Channel.new(
            source: row.key,
            sessions: row.sessions,
            previous_sessions: before.fetch(row.key, 0),
            visitors: row.visitors,
            new_visitors: list.select { |session| session.number == 1 }.map(&:visitor_id).uniq.size,
            returning_visitors: list.select(&:returning?).map(&:visitor_id).uniq.size,
            engagement_rate: row.engagement_rate,
            goals: row.goals
          )
        end.sort_by { |row| [-row.sessions, row.source.to_s] }
      end
    end

    # Every weekday and hour, quiet ones too, so the busiest stand out
    # against the rest; Monday first, as the week is read here.
    def views_by_day
      @views_by_day ||= begin
        counts = view_times.map(&:wday).tally
        [1, 2, 3, 4, 5, 6, 0].to_h do |day|
          [Date::DAYNAMES[day], counts.fetch(day, 0)]
        end
      end
    end

    def views_by_hour
      @views_by_hour ||= begin
        counts = view_times.map(&:hour).tally
        (0..23).to_h { |hour| [format("%02d:00", hour), counts.fetch(hour, 0)] }
      end
    end

    # Each kind's count per bucket, nil before a bucket's first synced day,
    # so a gap in the import isn't drawn as a clean stretch.
    def issues_by(starts)
      source = report
      synced = source.days_synced.filter_map do |date|
        starts.reverse.find { |start| start <= date }
      end.to_set
      ISSUE_KINDS.to_h do |name, label|
        counts = source.events(name).filter_map do |event|
          starts.reverse.find { |start| start <= event.date }
        end.tally
        [
          label,
          starts.map do |start|
            counts.fetch(start, 0) if synced.include?(start)
          end
        ]
      end
    end

    def issue_totals(within = period)
      ISSUE_KINDS.to_h do |name, label|
        [label, report(within).events(name).size]
      end
    end

    # Whether the period's new subscribers came back on a later day, up to
    # today: one who never returns subscribed for the mail alone. Only those
    # Mixpanel knew by a device can be followed.
    def subscriber_returns
      @subscriber_returns ||= begin
        firsts = report.sessions.select do |session|
          session.conversions.include?("newsletter") && session.device_id
        end
          .group_by(&:device_id).transform_values do |list|
            list.map(&:date).min
          end
        later = Session.human.where(:device_id.in => firsts.keys, :date.gt => firsts.values.min || period.from).pluck(:device_id, :date)
          .group_by(&:first).transform_values { |rows| rows.map(&:last).uniq }
        days = firsts.filter_map do |device, day|
          later.fetch(device, []).count { |date| date > day }.nonzero?
        end
        SubscriberReturns.new(
          subscribers: firsts.size,
          came_back: days.size,
          return_days: days
        )
      end
    end

    def reading_times?
      views_by_hour.values.any?(&:positive?)
    end

    # Counted as each headline figure is, so the parts add up to the total.
    # Nil where nothing was stored, since it may not have been synced.
    def trend(field, starts, within = period)
      return starts.map { nil } if starts.empty?

      source = report(within)
      buckets = Hash.new { |hash, start| hash[start] = [] }
      source.sessions.each do |session|
        start = starts.reverse.find { |date| date <= session.date }
        buckets[start] << session if start
      end
      synced = source.days_synced.filter_map do |date|
        starts.reverse.find { |start| start <= date }
      end.to_set
      starts.map do |start|
        next unless synced.include?(start)

        list = buckets[start]
        case field
        when :visitors then list.map(&:visitor_id).uniq.size
        when :views then list.sum(&:page_views)
        when :goals then list.count { |session| session.goals.any? }
        when :engagement_rate then (list.count(&:engaged).fdiv(list.size) if list.any?)
        when :read_through
          read = list.flat_map { |session| read_pages(session) }
          (read.count do |page|
            page["max_scroll_percent"].to_i >= Report::READ_THROUGH_PERCENT
          end.fdiv(read.size) if read.any?)
        when :seconds_per_view
          read = list.flat_map { |session| read_pages(session) }
          (read.sum { |page| page["engaged_seconds"].to_i }.fdiv(read.size).round(1) if read.any?)
        end
      end
    end

    # A tag's views are counted under each of a page's tags, so tags'
    # figures overlap and don't add up to the site's.
    def content_groups(grouping = :content_group, within = period)
      @content_groups ||= {}
      @content_groups[[grouping, within.key]] ||= begin
        labels = content_labels(within)
        names_of = ->(path) {
          labels[path] ? content_names(labels[path], grouping) : [NOT_SET]
        }
        groups = Hash.new do |hash, name|
          hash[name] = ContentGroup.new(
            name: name,
            pages: 0,
            views: 0,
            sessions: 0,
            engaged_sessions: 0,
            read_views: 0,
            engaged_seconds: 0,
            reads: 0
          )
        end
        pages(within).each_value do |row|
          names_of.(row.path).each do |name|
            group = groups[name]
            group.pages += 1
            group.views += row.views
            group.read_views += row.engaged_views
            group.engaged_seconds += row.engaged_seconds
            group.reads += row.read_through
          end
        end
        report(within).sessions.each do |session|
          session.pages.reject { |page| page["unviewed"] }.flat_map do |page|
            names_of.(page["path"])
          end.uniq.each do |name|
            groups[name].sessions += 1
            groups[name].engaged_sessions += 1 if session.engaged
          end
        end
        groups.values.sort_by { |group| [-group.views, group.name.to_s] }
      end
    end

    def content_groups?
      content_labels.values.any? { |label| label[:content_group].present? }
    end

    # Readers' own LCP once enough is reported, since that's the load time
    # reading actually followed; PageSpeed's lab run on a phone until then,
    # measured the same way for every page.
    def speed_source
      @speed_source ||= speed_points(source: :readers).any? ? :readers : :lab
    end

    def speed_points(source: speed_source)
      @speed_points ||= {}
      @speed_points[source] ||= begin
        lcp = source == :readers ? readers_lcp : lab_lcp
        pages.values.filter_map do |row|
          point = lcp[row.path]
          unless point && row.views >= MIN_VIEWS && row.engaged_views.positive?
            next
          end

          SpeedPoint.new(
            page_path: row.path,
            views: row.views,
            lcp_ms: point[:lcp_ms],
            performance: point[:performance],
            read_through: row.read_through_rate,
            source: source
          )
        end
      end
    end

    # Pearson's r between load time and read-through: below zero, slower
    # pages are read to the end less. Withheld on so few pages a single one
    # swings it.
    def speed_correlation(points = speed_points)
      return if points.size < MIN_SPEED_PAGES

      xs = points.map { |point| point.lcp_ms.to_f }
      ys = points.map(&:read_through)
      mean_x = xs.sum / xs.size
      mean_y = ys.sum / ys.size
      covariance = xs.zip(ys).sum { |x, y| (x - mean_x) * (y - mean_y) }
      spread = Math.sqrt(xs.sum { |x| (x - mean_x)**2 } * ys.sum { |y|
        (y - mean_y)**2
      })
      covariance / spread if spread.positive?
    end

    # With Safe Browsing's verdict, since a link readers follow most is
    # the one that does most harm once its site turns bad.
    def outbound_links(limit: 10)
      rows = outbound_clicks.group_by(&:url)
      checks = Google::SafeBrowsing::LinkCheck.where(:url.in => rows.keys).index_by(&:url)
      rows = rows.map do |url, clicks|
        OutboundLink.new(
          url: url,
          clicks: clicks.size,
          readers: clicks.filter_map(&:visitor_id).uniq.size,
          pages: clicks.filter_map(&:page_path).uniq.size,
          check: checks[url]
        )
      end.sort_by { |row| [-row.clicks, row.url] }
      rows.first(limit || rows.size)
    end

    def outbound_sites(within = period)
      outbound_clicks(within).each_with_object(Hash.new(0)) do |click, hosts|
        hosts[link_host(click.url) || click.url] += 1
      end
    end

    def outbound_pages(limit: 10)
      views = pages.transform_values(&:views)
      rows = outbound_clicks.group_by(&:page_path).map do |path, clicks|
        OutboundPage.new(
          page_path: path || "(unknown)",
          clicks: clicks.size,
          views: views.fetch(path, 0)
        )
      end.sort_by { |row| [-row.clicks, row.page_path] }
      rows.first(limit || rows.size)
    end

    def to_csv(export)
      CSV.generate do |csv|
        case export
        when "changes"
          csv << ["Page", "Views"]
          page_changes.sort_by { |row| [-row.change.abs, row.page_path] }.each do |row|
            csv << [row.page_path, CompareChange.cell(row.views, row.previous_views, compare: previous?)]
          end
        when "unengaging"
          csv << ["Page", "Views", "Reading time per view (s)", "Mean scroll (%)", "Exit rate"]
          unengaging_pages(limit: nil).each do |row|
            csv << [row.path, CompareChange.cell(row.views, previous_page_views.fetch(row.path, 0), compare: previous?),
              row.seconds_per_view.round(1), row.mean_scroll.round(1), row.exit_rate.round(4)]
          end
        when "read-through"
          csv << ["Page", "Views", "Measured views", "Read to the end", "Read-through rate", "Reading time per view (s)", "Most stop at"]
          read_through(limit: nil).each do |row|
            csv << [row.path, row.views, row.engaged_views, row.read_through, row.read_through_rate.round(4), row.seconds_per_view&.round(1),
              top_stop(row)&.heading]
          end
        when "stops"
          csv << ["Page", "Heading", "Readers who stopped there", "Share of measured views"]
          stops.each do |stop|
            csv << [stop.page_path, stop.heading, stop.readers, stop.share.round(4)]
          end
        when *CONTENT_GROUPINGS.keys
          csv << ["Name", "Pages", "Views", "Sessions", "Engagement rate", "Reading time per view (s)", "Read to the end", "Read-through rate"]
          content_groups(CONTENT_GROUPINGS.fetch(export)).each do |row|
            csv << [row.name, row.pages, row.views, row.sessions, row.engagement_rate&.round(4), row.seconds_per_read_view&.round(1), row.reads,
              row.read_rate&.round(4)]
          end
        when "landing-pages"
          csv << ["Landing page", "Sessions", "Engaged sessions", "Engagement rate", "Engagement per session (s)"]
          leaking_landing_pages(limit: nil).each do |row|
            csv << [row.key, CompareChange.cell(row.sessions, previous_landing_sessions.fetch(row.key, 0), compare: previous?),
              row.engaged, row.engagement_rate.round(4), row.seconds_per_session.round(1)]
          end
        when "sites"
          csv << ["Site", "Sessions", "Engagement rate"]
          referring_sites.each do |row|
            csv << [row.host, CompareChange.cell(row.sessions, row.previous_sessions, compare: previous?), row.engagement_rate&.round(4)]
          end
        when "channels"
          csv << ["Channel", "Sessions", "Visitors", "New visitors", "Returning visitors", "Engagement rate", "Goal sessions"]
          channels.each do |row|
            csv << [row.source, CompareChange.cell(row.sessions, row.previous_sessions, compare: previous?), row.visitors, row.new_visitors,
              row.returning_visitors, row.engagement_rate&.round(4), row.goals]
          end
        when "times"
          csv << ["Day", "Hour", "Views"]
          views_by_day.each { |day, views| csv << [day, nil, views] }
          views_by_hour.each { |hour, views| csv << [nil, hour, views] }
        when "outbound"
          csv << ["Link", "Clicks", "Readers", "Pages", "Safety"]
          outbound_links(limit: nil).each do |row|
            csv << [row.url, row.clicks, row.readers, row.pages, row.check.nil? ? "Not checked" : (row.check.flagged? ? "Flagged" : "Safe")]
          end
        end
      end
    end

    private

    def pages(within = period)
      @pages ||= {}
      @pages[within.key] ||= report(within).pages.index_by(&:path)
    end

    def landing_rows(within = period)
      @landing_rows ||= {}
      @landing_rows[within.key] ||= report(within).landing_pages(limit: nil).reject do |row|
        row.key == "(none)"
      end
    end

    def referrer_rows(within)
      own = Blog.host&.delete_prefix("www.")
      report(within).referrers(limit: nil).reject do |row|
        row.key == "(none)" || row.key == own
      end
    end

    def read_pages(session)
      session.pages.reject do |page|
        page["unviewed"] ||
          (page["engaged_seconds"].to_i.zero? && page["max_scroll_percent"].to_i.zero?)
      end
    end

    def view_times
      @view_times ||= report.sessions.flat_map do |session|
        session.pages.reject { |page| page["unviewed"] }.filter_map do |page|
          page["at"]&.in_time_zone
        end
      end
    end

    # The labels a page was last viewed with, as a page relabelled in the
    # period is grouped as it is now.
    def content_labels(within = period)
      @content_labels ||= {}
      @content_labels[within.key] ||= report(within).events(Event::PAGE_VIEW).each_with_object({}) do |event, labels|
        next if event.path.blank?

        labels[event.path] = {
          content_group: event.content_group,
          content_category: event.content_category,
          content_tags: event.content_tags
        }
      end
    end

    def content_names(label, grouping)
      if grouping == :content_tags
        return Array(label[:content_tags]).compact_blank.presence || [NOT_SET]
      end

      [label[grouping].presence || NOT_SET]
    end

    def outbound_clicks(within = period)
      @outbound_clicks ||= {}
      @outbound_clicks[within.key] ||= OutboundLinks.new(report(within).events).clicks
    end

    # p75 as Google rates a page, and only from pages with enough reports,
    # so a page read twice isn't placed by one slow visit.
    def readers_lcp
      report.events("LCP").group_by(&:path).each_with_object({}) do |(path, list), lcp|
        values = list.filter_map { |event| event.prop(:metric_value)&.to_f }.sort
        next if path.blank? || values.size < MIN_VITAL_REPORTS

        lcp[path] = {lcp_ms: values[(0.75 * (values.size - 1)).round]}
      end
    end

    def lab_lcp
      Google::PageSpeed::Result.where(strategy: "mobile", :lab_lcp_ms.ne => nil).only(:page_path, :lab_lcp_ms, :performance)
        .to_h do |result|
          [
            result.page_path,
            {lcp_ms: result.lab_lcp_ms, performance: result.performance}
          ]
        end
    end

    def link_host(url)
      URI.parse(url).host&.downcase&.delete_prefix("www.")
    rescue URI::InvalidURIError
      nil
    end
  end
end
