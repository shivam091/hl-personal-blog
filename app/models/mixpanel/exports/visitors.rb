# encoding: UTF-8

module Mixpanel
  module Exports
    class Visitors < Base
      TABLES = {
        "visitors" => ["Visitors", "Every device the search finds, in the list's order, with how often it came and what it did"]
      }.freeze

      # previous_total is nil when nothing was stored for the earlier period, so nothing reads as new.
      def initialize(visitors, total:, previous_total: nil)
        @visitors = visitors
        @total = total
        @previous = previous_total
        @options = {}
      end

      # Only the total has a change, as on the page: a row is one device with nothing earlier to set it against.
      def visitors(csv)
        was = previous
        csv << ["Visitor", "Subscriber", "Visits", "Pages", "Reading (s)", "Last seen", "First seen", "Country", "Device", "Did"]
        csv << ["Total: #{cell(@total.visitors, was&.visitors)} visitors", nil, cell(@total.sessions, was&.sessions),
          cell(@total.page_views, was&.page_views), cell(@total.engaged_seconds, was&.engaged_seconds)]
        @visitors.each do |visitor|
          csv << [
            visitor.id,
            visitor.user_id,
            visitor.sessions,
            visitor.page_views,
            visitor.engaged_seconds,
            visitor.last_seen&.iso8601,
            visitor.first_seen&.iso8601,
            visitor.country,
            visitor.device,
            visitor.conversions.map do |key|
              Session::CONVERSIONS.dig(key, 0) || key
            end.join("; ").presence
          ]
        end
      end
    end
  end
end
