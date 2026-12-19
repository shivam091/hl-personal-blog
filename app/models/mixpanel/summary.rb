# encoding: UTF-8

module Mixpanel
  # Views come from page_viewed events, so a page reached without a session
  # (an event sent before the reader's consent resolved) still counts.
  class Summary
    Totals = Struct.new(
      :views,
      :active_users,
      :sessions,
      :engaged_sessions,
      :engagement_seconds,
      :key_events,
      keyword_init: true
    ) do
      class << self
        def zero = new(
          views: 0,
          active_users: 0,
          sessions: 0,
          engaged_sessions: 0,
          engagement_seconds: 0,
          key_events: 0
        )
      end

      def engagement_rate = sessions.zero? ? 0.0 : engaged_sessions.fdiv(sessions)
      def bounce_rate = sessions.zero? ? 0.0 : 1 - engagement_rate
      def engagement_seconds_per_session = sessions.zero? ? 0.0 : engagement_seconds.fdiv(sessions)
    end

    attr_reader :period, :country

    # With likely bots only where Mixpanel is set against the blog's own views, which count them too.
    def initialize(period, country: nil, likely_bots: false)
      @period = period
      @country = country
      @kept = likely_bots ? :undeclared : :human
    end

    def any?
      Event.exists?
    end

    def views(within = period)
      daily_views(within).compact.sum
    end

    def sessions(within = period)
      @sessions ||= {}
      @sessions[within.key] ||= totals_of(sessions_in(within))
    end

    def engagement_seconds_per_session(within = period)
      totals = sessions(within)
      totals.engagement_seconds_per_session if totals.sessions.positive?
    end

    def previous?
      return @previous if defined?(@previous)

      @previous = period.compare_countries? ||
                    Event.where(:date.lte => period.previous.from).exists?
    end

    # Nil on days not synced, so a gap in the import isn't drawn as no views.
    def daily_views(within = period)
      @daily_views ||= {}
      @daily_views[within.key] ||= begin
        counts = count_by(within, "$date")
        synced = days_with_data(within)
        (within.from..within.to).map do |date|
          counts.fetch(date, 0) if synced.include?(date)
        end
      end
    end

    def pages(within = period)
      @pages ||= {}
      @pages[within.key] ||= count_by(within, "$path").to_h do |path, views|
        [path, Totals.zero.tap { |totals| totals.views = views }]
      end
    end

    def page_totals(page_path, within = period)
      path = page_path.to_s.start_with?("/") ? page_path.to_s : "/#{page_path}"
      path = path.chomp("/") if path.length > 1
      views = pages(within).fetch(path, Totals.zero).views
      list = sessions_in(within).select do |session|
        session.pages.any? { |page| page["path"] == path }
      end
      seconds = list.sum do |session|
        session.pages.select { |page| page["path"] == path }.sum do |page|
          page["engaged_seconds"].to_i
        end
      end
      totals_of(list).tap do |totals|
        totals.views = views
        totals.engagement_seconds = seconds
      end
    end

    def countries(within = period)
      @countries ||= {}
      @countries[within.key] ||= Event.collection.aggregate([
        {"$match" => page_views(within, country: false).selector},
        {"$group" => {"_id" => "$country", "views" => {"$sum" => 1}}}
      ]).to_h { |row| [row["_id"].presence || "ZZ", row["views"]] }
    end

    def pages_by_country(within = period)
      Event.collection.aggregate([
        {"$match" => page_views(within, country: false).selector},
        {
          "$group" => {
            "_id" => {"path" => "$path", "country" => "$country"},
            "views" => {"$sum" => 1}
          }
        }
      ]).to_h do |row|
        [[row["_id"]["path"], row["_id"]["country"].presence || "ZZ"], row["views"]]
      end
    end

    def days_with_data(within = period)
      @days ||= {}
      @days[within.key] ||= Event.synced_dates(within)
    end

    private

    def page_views(within, country: true)
      scope = within.apply(Event.public_send(@kept).where(name: Event::PAGE_VIEW))
      code = within.country || self.country if country
      code ? scope.where(country: CountryCodes.criterion(code)) : scope
    end

    def count_by(within, field)
      Event.collection.aggregate([
        {"$match" => page_views(within).selector},
        {"$group" => {"_id" => field, "views" => {"$sum" => 1}}}
      ]).to_h do |row|
        [row["_id"].is_a?(Time) ? row["_id"].to_date : row["_id"], row["views"]]
      end
    end

    def sessions_in(within)
      @session_lists ||= {}
      @session_lists[within.key] ||= begin
        scope = within.apply(Session.public_send(@kept))
        code = within.country || country
        scope = scope.where(country: CountryCodes.criterion(code)) if code
        scope.only(
          :device_id,
          :distinct_id,
          :engaged,
          :engaged_seconds,
          :conversions,
          :pages,
          :page_views
        ).to_a
      end
    end

    def totals_of(list)
      Totals.new(
        views: list.sum(&:page_views),
        active_users: list.map(&:visitor_id).uniq.size,
        sessions: list.size,
        engaged_sessions: list.count(&:engaged),
        engagement_seconds: list.sum(&:engaged_seconds),
        key_events: list.sum { |session| session.goals.size }
      )
    end
  end
end
