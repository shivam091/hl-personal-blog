# encoding: UTF-8

module Mixpanel
  # An event carries up to twenty properties, and those holding one value throughout would bury the
  # few worth comparing.
  class EventProperties
    NONE = "(none)"
    LIMIT = 10
    # An advert's or link's own mark, different on nearly every visit, so it never adds up to anything.
    CLICK_IDS = %w[fbclid].freeze
    # Every kind of event has these, so among its own they'd hide what sets it apart.
    VISIT_KEYS = %w[path page_type content_group country device browser theme consent_status initial_source].freeze

    SPREAD = {"Median" => 0.5, "75th percentile" => 0.75, "Highest" => 1.0}.freeze

    Property = Data.define(:key, :own, :counts, :numbers) do
      include Percentile

      def spread(share) = percentile(numbers, share)

      def top = counts.first(LIMIT)

      def count(value) = counts.to_h.fetch(value, 0)

      # Ten of the many values a time or a size takes say nothing of how they're spread.
      def numeric? = numbers.any? && counts.size > LIMIT

      def missing = count(NONE)
    end

    def initialize(events)
      @events = events
    end

    def total
      @events.size
    end

    # Fewest values first, so the card opens on what sums the event up best.
    def varying
      @varying ||= begin
        own, visit = all.select { |property| property.counts.size > 1 }.partition(&:own)
        own.sort_by { |property| [property.counts.size, property.key] } + visit
      end
    end

    # One no event carries is left out, as there's nothing to say of it.
    def constant
      @constant ||= all.select { |property| property.counts.size == 1 }
        .to_h { |property| [property.key, property.counts.first.first] }.reject do |_, value|
          value == NONE
        end
    end

    def find(key)
      all.find { |property| property.key == key }
    end

    private

    def all
      @all ||= (@events.flat_map { |event| event.props.keys }.uniq - CLICK_IDS).sort.map do |key|
        property(key, own: true)
      end +
        VISIT_KEYS.map { |key| property(key, own: false) }
    end

    def property(key, own:)
      values = @events.map do |event|
        own ? without_click_ids(event.prop(key)) : visit_value(event, key)
      end
      present = values.reject { |value| value.to_s.empty? }
      Property.new(
        key: key,
        own: own,
        numbers: (present.all?(Numeric) ? present : []),
        counts: values.map { |value| value.to_s.presence || NONE }.tally.sort_by do |value, count|
          [-count, value]
        end
      )
    end

    # A query string carrying one would be as unlike the rest as the id itself.
    def without_click_ids(value)
      return value unless value.is_a?(String) && value.start_with?("?")

      kept = value.delete_prefix("?").split("&").reject do |pair|
        CLICK_IDS.include?(pair.split("=").first)
      end
      "?#{kept.join("&")}" if kept.any?
    end

    # Kept only on the events a visit opens with, so the rest have it from their session.
    def visit_value(event, key)
      return event[key] if event[key].present?

      session = sessions[event.session_id]
      case key
      when "browser", "theme" then session&.public_send(key)
      when "initial_source" then session&.source
      when "content_group" then session && session.pages.find do |page|
        page["path"] == event.path
      end&.dig("content_group")
      end
    end

    def sessions
      @sessions ||= Session.where(:_id.in => @events.filter_map(&:session_id).uniq).only(:browser, :theme, :source, :pages).index_by(&:id)
    end
  end
end
