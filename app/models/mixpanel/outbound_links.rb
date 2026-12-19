# encoding: UTF-8

module Mixpanel
  # Links readers followed off the blog, from whichever of the blog's own
  # events carries the address whole. Only absolute web addresses on another host, since
  # a relative one stays on the blog and a mailto or bare host can't be
  # opened or checked.
  class OutboundLinks
    Click = Struct.new(
      :url,
      :page_path,
      :session_id,
      :visitor_id,
      :time,
      keyword_init: true
    )
    URL_PROPS = %w[href destination link_url url].freeze

    class << self
      # Every link ever followed, as a link can turn bad long after it was
      # last clicked.
      def urls
        matches = URL_PROPS.map { |key| {"props.#{key}" => %r{\Ahttps?://}i} }
        Event.human.or(*matches).only(:props).to_a.filter_map do |event|
          url_of(event)
        end.uniq.sort
      end

      def url_of(event)
        URL_PROPS.lazy.map do |key|
          event.prop(key)
        end.find { |value| outbound?(value) }
      end

      def outbound?(value)
        unless value.is_a?(String) && value.match?(%r{\Ahttps?://}i)
          return false
        end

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
      @clicks ||= @events.filter_map do |event|
        url = self.class.url_of(event)
        next unless url

        Click.new(
          url: url,
          page_path: event.path,
          session_id: event.session_id,
          visitor_id: event.device_id || event.distinct_id,
          time: event.time
        )
      end
    end
  end
end
