# encoding: UTF-8

module Google
  module Analytics
    class EngagementController < ApplicationController
      include DailyReport

      # A session has one landing page, so sessions lead.
      LANDING_PAGE_METRICS = [
        DailyReport::Metric.new(field: :sessions, label: "Sessions", format: :count, icon: "activity",
          hint: "The number of sessions that began on your website."),
        DailyReport::Metric.new(field: :active_users, label: "Active users", format: :count, icon: "users", hint: AcquisitionController::USERS_HINT),
        DailyReport::Metric.new(field: :new_users, label: "New users", format: :count, icon: "plus",
          hint: "The number of users who interacted with your site for the first time."),
        DailyReport::Metric.new(field: :average_engagement_seconds_per_session, label: "Average engagement time per session",
          format: :duration, icon: "clock", hint: "The average time your website was in focus in a user's browser, per session."),
        DailyReport::Metric.new(field: :key_events, label: "Key events", format: :count, icon: "check-circle",
          hint: AcquisitionController::KEY_EVENTS_HINT, row_change: true)
      ].freeze

      # By page path rather than title: the site's titles lag a client-side navigation, so GA
      # files some pages under the title of the one before. With
      # Acquisition's session figures too, which GA keeps out of this report,
      # so a page's visits read beside its views.
      PAGE_METRICS = [
        *AcquisitionController::METRICS.index_by(&:field)
          .values_at(:views, :active_users, :views_per_active_user, :new_users, :sessions, :engaged_sessions, :engagement_rate,
            :engaged_sessions_per_active_user),
        DailyReport::Metric.new(field: :average_engagement_seconds, label: "Average engagement time per active user", format: :duration,
          icon: "clock", hint: "The average time your website was in focus in a user's browser, per active user."),
        *AcquisitionController::METRICS.index_by(&:field).values_at(:events_per_session, :event_count, :key_events)
      ].freeze

      KEY_EVENT_METRICS = [
        DailyReport::Metric.new(field: :key_events, label: "Key events", format: :count, icon: "check-circle",
          hint: AcquisitionController::KEY_EVENTS_HINT),
        DailyReport::Metric.new(field: :total_users, label: "Total users", format: :count, icon: "users",
          hint: "The number of distinct users who have logged at least one event, regardless of whether the site was in use when that event was logged."),
        DailyReport::Metric.new(field: :active_users, label: "Active users", format: :count, icon: "users", hint: AcquisitionController::USERS_HINT)
      ].freeze

      # Clicks rather than Event count, since every row is one click event.
      OUTBOUND_LINK_METRICS = [
        DailyReport::Metric.new(field: :event_count, label: "Clicks", format: :count, icon: "mouse-pointer",
          hint: "The number of times users clicked a link that led away from the site."),
        DailyReport::Metric.new(field: :total_users, label: "Total users", format: :count, icon: "users",
          hint: "The number of distinct users who clicked the link."),
        DailyReport::Metric.new(field: :active_users, label: "Active users", format: :count, icon: "users", hint: AcquisitionController::USERS_HINT)
      ].freeze

      # Shared by a tab and its splits, so a search means the same in each.
      EVENT_SEARCH = Filtering::Contains.new(:event, field: :event_name, label: "Event contains", placeholder: "e.g. scroll")
      KEY_EVENT_SEARCH = Filtering::Contains.new(:event, field: :event_name, label: "Event contains", placeholder: "e.g. sign_up")
      TITLE_SEARCH = Filtering::Contains.new(:page_title, field: :page_title, label: "Title contains", placeholder: "e.g. CSS Grid")
      LINK_SEARCH = Filtering::Contains.new(:link_url, field: :link_url, label: "Link contains", placeholder: "e.g. github.com")
      LABEL_SEARCHES = [Filtering::Contains.new(:event, field: :event_name, label: "Event contains", placeholder: "e.g. share"),
        Filtering::Contains.new(:event_label, field: :event_label, label: "Label contains", placeholder: "e.g. GitHub")].freeze
      SOURCE_SEARCH = Filtering::Contains.new(:source, field: :source, label: "Source contains", placeholder: "e.g. google or t.co")
      SELECTION_SEARCHES = [Filtering::Contains.new(:content_type, field: :content_type, label: "Type contains", placeholder: "e.g. toc"),
        Filtering::Contains.new(:content_id, field: :content_id, label: "ID contains", placeholder: "e.g. GitHub")].freeze
      # Without sessions, which these reports don't show.
      USER_LIVE_METRICS = {total_users: "totalUsers", active_users: "activeUsers"}.freeze
      LANDING_PAGE_LIVE_METRICS = {sessions: "sessions", active_users: "activeUsers", new_users: "newUsers"}.freeze
      MISSING_PAGE_EVENT = "page_not_found"
      # Views lead, since every row is the views one page got from another.
      NAVIGATION_METRICS = [
        *AcquisitionController::METRICS.index_by(&:field).values_at(:views, :active_users),
        PAGE_METRICS.find { |metric| metric.field == :average_engagement_seconds }
      ].freeze
      SCROLL_METRICS = [
        *AcquisitionController::METRICS.index_by(&:field).values_at(:views, :active_users),
        DailyReport::Metric.new(field: :scrolls, label: "Scrolls", format: :count, icon: "arrow-down",
          hint: "The number of times a page was scrolled to 90% of its length, which GA records once per page view."),
        DailyReport::Metric.new(field: :scroll_rate, label: "Scrolled to the end", format: :rate, icon: "gauge",
          hint: "The share of views that reached 90% of the page (Scrolls divided by Views)."),
        PAGE_METRICS.find { |metric| metric.field == :average_engagement_seconds }
      ].freeze

      BREAKDOWNS = {
        "events" => DailyReport::Breakdown.new(key: "events", label: "Events", keys: [:event_name], headings: ["Event"],
          criteria: -> { EventStat.all },
          search: [EVENT_SEARCH]),
        # Under Events, as GA's secondary dimension is; still at its old path,
        # so links to it keep working.
        "pages" => DailyReport::Breakdown.new(key: "pages", label: "Events by page", keys: %i[event_name page_path],
          headings: %w[Event Page], criteria: -> { EventStat.all }, parent: "events", split_label: "By page",
          search: [EVENT_SEARCH]),
        # Only events marked as key events, and GA's users for those alone, so
        # the Total row isn't every event's.
        "key-events" => DailyReport::Breakdown.new(key: "key-events", label: "Key events", keys: [:event_name], headings: ["Key event"],
          criteria: -> { EventStat.where(:key_events.gt => 0) }, metrics: KEY_EVENT_METRICS, chart_metric: :key_events,
          live_metrics: USER_LIVE_METRICS, live_filters: [["isKeyEvent", "EXACT", "true"]],
          search: [KEY_EVENT_SEARCH]),
        "key-event-pages" => DailyReport::Breakdown.new(key: "key-event-pages", label: "Key events + pages", keys: %i[event_name page_path],
          headings: ["Key event", "Page"], criteria: -> { EventStat.where(:key_events.gt => 0) }, metrics: KEY_EVENT_METRICS, chart_metric: :key_events,
          live_metrics: USER_LIVE_METRICS, live_filters: [["isKeyEvent", "EXACT", "true"]], parent: "key-events", split_label: "By page",
          search: [KEY_EVENT_SEARCH]),
        # Every event on a page together, which page traffic doesn't store.
        "pages-and-screens" => DailyReport::Breakdown.new(key: "pages-and-screens", label: "Pages and screens", keys: [:page_path],
          headings: ["Page path"], criteria: -> { Stat.all }, metrics: PAGE_METRICS, live_metrics: AcquisitionController::LIVE_METRICS,
          chart_metric: :views, merged: {criteria: -> { EventStat.all }, fields: %i[event_count]}),
        # GA's own grouping for the same report, kept beside the paths since
        # a page that sent the wrong title only shows up when the two are
        # compared.
        "page-titles" => DailyReport::Breakdown.new(key: "page-titles", label: "Page titles", keys: [:page_title],
          headings: ["Page title and screen class"], criteria: -> { Stat.all }, metrics: PAGE_METRICS,
          live_metrics: AcquisitionController::LIVE_METRICS, chart_metric: :views,
          search: [TITLE_SEARCH]),
        "page-title-paths" => DailyReport::Breakdown.new(key: "page-title-paths", label: "Page titles + paths", keys: %i[page_title page_path],
          headings: ["Page title and screen class", "Page path"], criteria: -> { Stat.all }, metrics: PAGE_METRICS,
          live_metrics: AcquisitionController::LIVE_METRICS, chart_metric: :views, parent: "page-titles", split_label: "By page path",
          search: [TITLE_SEARCH]),
        "outbound-links" => DailyReport::Breakdown.new(key: "outbound-links", label: "Outbound links", keys: [:link_url],
          headings: ["Link URL"], criteria: -> { OutboundLinkStat.all }, metrics: OUTBOUND_LINK_METRICS, chart_metric: :event_count,
          live_metrics: USER_LIVE_METRICS,
          search: [LINK_SEARCH]),
        "outbound-link-pages" => DailyReport::Breakdown.new(key: "outbound-link-pages", label: "Outbound links + pages", keys: %i[link_url page_path],
          headings: ["Link URL", "Page"], criteria: -> { OutboundLinkStat.all }, metrics: OUTBOUND_LINK_METRICS, chart_metric: :event_count,
          live_metrics: USER_LIVE_METRICS, parent: "outbound-links", split_label: "By page",
          search: [LINK_SEARCH]),
        # By event too, since a label like "posts" means one thing on Show
        # more and another on Share.
        "event-labels" => DailyReport::Breakdown.new(key: "event-labels", label: "Event labels", keys: %i[event_name event_label],
          headings: ["Event", "Event label"], criteria: -> { EventLabelStat.labelled }, live_filters: EventLabelStat::LABELLED,
          live_metrics: USER_LIVE_METRICS,
          search: LABEL_SEARCHES),
        "event-label-pages" => DailyReport::Breakdown.new(key: "event-label-pages", label: "Event labels + pages", keys: %i[event_name event_label page_path],
          headings: ["Event", "Event label", "Page"], criteria: -> { EventLabelStat.labelled }, live_filters: EventLabelStat::LABELLED,
          live_metrics: USER_LIVE_METRICS,
          parent: "event-labels", split_label: "By page", search: LABEL_SEARCHES),
        "event-methods" => DailyReport::Breakdown.new(key: "event-methods", label: "Event methods", keys: %i[event_name event_method],
          headings: %w[Event Method], criteria: -> { EventLabelStat.with_method }, live_filters: EventLabelStat::WITH_METHOD,
          live_metrics: USER_LIVE_METRICS,
          search: [EVENT_SEARCH]),
        "event-method-pages" => DailyReport::Breakdown.new(key: "event-method-pages", label: "Event methods + pages",
          keys: %i[event_name event_method page_path], headings: %w[Event Method Page], criteria: -> { EventLabelStat.with_method }, live_filters: EventLabelStat::WITH_METHOD,
          live_metrics: USER_LIVE_METRICS, parent: "event-methods", split_label: "By page",
          search: [EVENT_SEARCH]),
        # By type and id together, since an id like a heading's means nothing
        # without knowing it was the contents that was clicked.
        "content-selections" => DailyReport::Breakdown.new(key: "content-selections", label: "Content clicks", keys: %i[content_type content_id],
          headings: ["Content type", "Content ID"], criteria: -> { SelectContentStat.all }, metrics: OUTBOUND_LINK_METRICS,
          chart_metric: :event_count, live_metrics: USER_LIVE_METRICS,
          search: SELECTION_SEARCHES),
        "content-selection-pages" => DailyReport::Breakdown.new(key: "content-selection-pages", label: "Content clicks + pages",
          keys: %i[content_type content_id page_path], headings: ["Content type", "Content ID", "Page"], criteria: -> { SelectContentStat.all },
          metrics: OUTBOUND_LINK_METRICS, chart_metric: :event_count, live_metrics: USER_LIVE_METRICS,
          parent: "content-selections", split_label: "By page", search: SELECTION_SEARCHES),
        # From the sources' rows added up by page, since a landing page alone
        # is those rows without the split.
        "landing-pages" => DailyReport::Breakdown.new(key: "landing-pages", label: "Landing page", keys: [:page_path],
          headings: ["Landing page"], criteria: -> { LandingSourceStat.all }, metrics: LANDING_PAGE_METRICS,
          live_metrics: LANDING_PAGE_LIVE_METRICS, chart_metric: :sessions),
        "landing-page-sources" => DailyReport::Breakdown.new(key: "landing-page-sources", label: "Landing page + source",
          keys: %i[page_path channel_group source medium], headings: ["Landing page", "Channel", "Source", "Medium"],
          criteria: -> { LandingSourceStat.all }, metrics: LANDING_PAGE_METRICS, live_metrics: LANDING_PAGE_LIVE_METRICS,
          chart_metric: :sessions, parent: "landing-pages", split_label: "By source", search: [SOURCE_SEARCH]),
        # Pages' views against the scrolls on them, which page traffic
        # stores only as part of every event.
        "scroll-depth" => DailyReport::Breakdown.new(key: "scroll-depth", label: "Scroll depth", keys: [:page_path],
          headings: ["Page path"], criteria: -> { Stat.all }, metrics: SCROLL_METRICS, live_metrics: {active_users: "activeUsers"},
          chart_metric: :views, merged: {criteria: -> { EventStat.where(event_name: "scroll") }, fields: {scrolls: :event_count}}),
        # Only the blog's own pages as referrers, which Acquisition leaves
        # out as no referral.
        "internal-navigation" => DailyReport::Breakdown.new(key: "internal-navigation", label: "Internal navigation",
          keys: %i[referrer page_path], headings: ["Previous page", "Page"],
          criteria: -> { AudienceStat.where(referrer: /#{Regexp.escape(AcquisitionController.own_referrer)}/i) },
          live_filters: -> { [["pageReferrer", "CONTAINS", AcquisitionController.own_referrer]] }, metrics: NAVIGATION_METRICS,
          live_metrics: {active_users: "activeUsers"}, chart_metric: :views,
          search: [Filtering::Contains.new(:referrer, field: :referrer, label: "Previous page contains", placeholder: "e.g. /post/")]),
        # What linked to the pages readers found missing, so a broken link
        # can be fixed where it is.
        "missing-pages" => DailyReport::Breakdown.new(key: "missing-pages", label: "Missing pages", keys: %i[page_path referrer],
          headings: ["Missing page", "Referrer"], criteria: -> { AudienceStat.in(page_path: EventStat.paths_for(MISSING_PAGE_EVENT)) },
          live_filters: -> { missing_page_filters },
          metrics: NAVIGATION_METRICS, live_metrics: {active_users: "activeUsers"}, chart_metric: :views,
          search: [Filtering::Contains.new(:referrer, field: :referrer, label: "Referrer contains", placeholder: "e.g. google")])
      }.freeze
      METRICS = [
        DailyReport::Metric.new(field: :event_count, label: "Event count", format: :count, icon: "mouse-pointer",
          hint: "The number of times users triggered an event."),
        DailyReport::Metric.new(field: :total_users, label: "Total users", format: :count, icon: "users",
          hint: "The number of distinct users who have logged at least one event, regardless of whether the site was in use when that event was logged."),
        DailyReport::Metric.new(field: :active_users, label: "Active users", format: :count, icon: "users", hint: AcquisitionController::USERS_HINT),
        DailyReport::Metric.new(field: :event_count_per_active_user, label: "Event count per active user", format: :ratio, icon: "activity",
          hint: "The average number of events per active user (Event count divided by Active users)."),
        DailyReport::Metric.new(field: :events_per_session, label: "Events per session", format: :ratio, icon: "activity",
          hint: "The average number of events per session (Event count divided by Sessions)."),
        DailyReport::Metric.new(field: :key_events, label: "Key events", format: :count, icon: "check-circle",
          hint: AcquisitionController::KEY_EVENTS_HINT, row_change: true)
      ].freeze
      SHOW_SHARES = true
      CHART_METRIC = :event_count
      EVENT_FILTERING = true
      # A reader triggers events over many days and pages, so these are GA's
      # own counts for the period rather than the stored rows added up.
      LIVE_METRICS = {total_users: "totalUsers", active_users: "activeUsers", sessions: "sessions"}.freeze
      EXPORT_NAME = "analytics-engagement"
      LIST_LAYOUT = "analytics_engagement"
      SYNC_SOURCE = "Google Analytics"
      SYNC_KIND = "analytics"
      # The blog's own reader events, named as it sends them, so what readers
      # do on a page reads apart from GA's automatic events.
      READER_INTERACTIONS = {
        "article_read" => "Finished reading", "like" => "Liked", "copy_code" => "Copied code", "cover_image_open" => "Opened a cover image",
        "demo_interact" => "Tried a demo", "sandbox_run" => "Ran a sandbox", "sandbox_edit" => "Edited a sandbox",
        "sandbox_reset" => "Reset a sandbox", "sandbox_download" => "Downloaded a sandbox", "sandbox_open_external" => "Opened a sandbox elsewhere",
        "consent_choice" => "Answered the cookie banner", "page_not_found" => "Hit a missing page"
      }.freeze
      # So the contents, related entries and the like each read as an
      # interaction of their own, though all arrive as one select_content event.
      CONTENT_SELECTIONS = {
        "toc" => "Used the contents", "related" => "Opened a related entry", "prev_next" => "Went to the previous or next entry",
        "article_link" => "Followed a link in an entry", "search_result" => "Opened a search result", "show_more" => "Showed more entries",
        "core_stack" => "Opened a core stack item", "social" => "Opened a social profile"
      }.freeze
      # Keyed apart from the event names, so a content type can't be taken
      # for an event of the same name.
      SELECTION_PREFIX = "#{SelectContentStat::EVENT}:"
      INTERACTIONS = READER_INTERACTIONS.merge(CONTENT_SELECTIONS.transform_keys { |type| "#{SELECTION_PREFIX}#{type}" }).freeze
      # So a period spanning the blog's switch to select_content, or compared
      # with one before it, keeps its trend rather than starting from nothing.
      LEGACY_SELECTIONS = {
        "toc_click" => "toc", "related_click" => "related", "prev_next_click" => "prev_next",
        "article_link_click" => "article_link", "search_result_click" => "search_result"
      }.freeze

      class << self
        # GA refuses an empty pattern, so with no missing page yet it's
        # asked for a path no page has.
        def missing_page_filters
          paths = EventStat.paths_for(MISSING_PAGE_EVENT)
          return [["pagePath", "EXACT", SyncService::NOT_SET]] if paths.empty?

          [["pagePath", "FULL_REGEXP", paths.map { |path| Regexp.escape(path) }.join("|")]]
        end
      end

      helper_method :interaction_path

      private

      # Only on the events tab, whose rows they're a summary of.
      def load_page
        super
        return unless @breakdown.key == "events"

        @interactions = interaction_counts(@period)
        @interaction_views = Stat.grouped(@filtering.apply(@period.apply(Stat.all)), by: []).totals.views
        # Only when the earlier period was synced, as for the report's own
        # figures, so a first period doesn't read as a jump from nothing.
        @previous_interactions = interaction_counts(@period.previous) if @previous_totals
      end

      # One count per label, whichever event the clicks arrived as, so a bar
      # and its comparison with the period before measure the same thing.
      def interaction_counts(period)
        counts = {}
        add = ->(key, count) { counts[key] = counts.fetch(key, 0) + count }
        events = @filtering.apply(period.apply(EventStat.where(:event_name.in => READER_INTERACTIONS.keys + LEGACY_SELECTIONS.keys)))
        EventStat.grouped(events, by: [:event_name]).each do |row|
          legacy = LEGACY_SELECTIONS[row[:event_name]]
          add.(legacy ? "#{SELECTION_PREFIX}#{legacy}" : row[:event_name], row.event_count)
        end
        return counts unless selections_searched?

        selections = PATH_SEARCH.apply(period.apply(SelectContentStat.where(:content_type.in => CONTENT_SELECTIONS.keys)), @filtering.values)
        SelectContentStat.grouped(selections, by: [:content_type]).each { |row| add.("#{SELECTION_PREFIX}#{row[:content_type]}", row.event_count) }
        counts
      end

      # The events tab searches event names, which select_content rows don't
      # store, so they count only while the search would match that name.
      def selections_searched?
        term = @filtering.values[EVENT_SEARCH.name]
        term.blank? || SelectContentStat::EVENT.include?(term.downcase)
      end

      # A content type's own rows rather than the event's page, since every
      # kind shares the one select_content event.
      def interaction_path(key)
        type = key.delete_prefix(SELECTION_PREFIX)
        if type == key
          google_analytics_event_path(key, **@period.query)
        else
          google_analytics_engagement_breakdown_path("content-selections", content_type: type, **@period.query)
        end
      end
    end
  end
end
