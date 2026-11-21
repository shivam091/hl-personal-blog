# encoding: UTF-8

module Mixpanel
  module Exports
    class Sessions < Base
      TABLES = {
        "sessions" => ["Sessions", "Every session the search and tab find, newest first, with where it came from and what it did"]
      }.freeze

      # The list isn't a report: it's the search's sessions, unpaged, with the totals the page works out for them.
      # previous_total stands in for the earlier period, nil when nothing was stored then, so nothing reads as new.
      def initialize(sessions, total:, previous_total: nil)
        @sessions = sessions
        @total = total
        @previous = previous_total
        @options = {}
      end

      # Only the total has a change, as on the page: a row is one visit with nothing earlier to set it against.
      def sessions(csv)
        was = previous
        csv << ["Session", "Started", "Visitor", "Source", "Referring site", "Campaign", "City", "Country", "Device", "Browser", "Visit number",
          "Bot", "Pages", "Reading (s, Total per session)", "Length (s, Total per session)", "Did (Total: goal sessions)", "Rage clicks", "Dead clicks", "Script errors"]
        csv << ["Total: #{cell(@total.sessions, was&.sessions)} sessions", nil, cell(@total.visitors, was&.visitors), nil, nil, nil, nil, nil, nil, nil, nil,
          nil, cell(@total.page_views, was&.page_views), cell(seconds(@total.seconds_per_session), seconds(was&.seconds_per_session)),
          cell(seconds(@total.duration_per_session), seconds(was&.duration_per_session)), cell(@total.goals, was&.goals)]
        @sessions.each do |session|
          csv << [session.id, session.started_at&.iso8601, session.visitor_id, session.source, session.referring_domain, session.campaign,
            session.city, session.country, session.device, session.browser, session.number, (session.bot ? session.bot_name || "bot" : ("likely" if session.bot_sign)),
            session.page_views, session.engaged_seconds, session.duration_seconds, did(session.conversions),
            session.rage_clicks, session.dead_clicks, session.js_errors]
        end
      end

      private

      def did(conversions)
        conversions.map { |key| Session::CONVERSIONS.dig(key, 0) || key }.join("; ").presence
      end
    end
  end
end
