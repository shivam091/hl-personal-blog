# encoding: UTF-8

module Mixpanel
  # Links readers followed off the blog, from whichever event names the
  # address: Mixpanel's autocaptured click, or one of the blog's own events
  # that carries it whole. Only absolute web addresses on another host, since
  # a relative one stays on the blog and a mailto or bare host can't be
  # opened or checked.
  class OutboundLinks
    Click = Struct.new(:url, :page_path, :session_id, :visitor_id, :time, keyword_init: true)
    URL_PROPS = %w[href destination link_url url].freeze
    # A click the blog reports itself is usually autocaptured as well, so
    # the two are one click when this close.
    SAME_CLICK = 5

    class << self
      # Every link ever followed, as a link can turn bad long after it was
      # last clicked.
      def urls
        matches = URL_PROPS.map { |key| {"props.#{key}" => %r{\Ahttps?://}i} }
        Event.human.or(*matches).only(:props).to_a.filter_map { |event| url_of(event) }.uniq.sort
      end

      def url_of(event)
        URL_PROPS.lazy.map { |key| event.prop(key) }.find { |value| outbound?(value) }
      end

      def outbound?(value)
        return false unless value.is_a?(String) && value.match?(%r{\Ahttps?://}i)

        host = URI.parse(value).host&.downcase&.delete_prefix("www.")
        host.present? && host != Blog.host&.delete_prefix("www.")
      rescue URI::InvalidURIError
        false
      end
    end

    def initialize(events)
      @events = events
    end

    def clicks
      @clicks ||= begin
        all = @events.filter_map do |event|
          url = self.class.url_of(event)
          next unless url

          [event.name == Event::CLICK, Click.new(url: url, page_path: event.path, session_id: event.session_id,
            visitor_id: event.device_id || event.distinct_id, time: event.time)]
        end
        captured, reported = all.partition(&:first).map { |pairs| pairs.map(&:last) }
        by_link = captured.group_by { |click| [click.session_id, click.url] }
        captured + reported.reject do |click|
          by_link.fetch([click.session_id, click.url], []).any? { |other| click.time && other.time && (click.time - other.time).abs <= SAME_CLICK }
        end
      end
    end
  end
end
