# encoding: UTF-8

module Mixpanel
  # A month's events and replays against the plan's allowance. Mixpanel has
  # no API for its billing, so the events are counted from each day's export
  # as it was synced (DailyVolume). A day synced before that was recorded is
  # counted from the events stored, which leaves out Mixpanel's bookkeeping
  # and other hosts' hits, so the month then reads low and says so.
  # The allowances are the Free plan's unless credentials mixpanel.monthly_events
  # and mixpanel.monthly_replays say otherwise.
  # https://mixpanel.com/pricing
  class Usage
    MONTHLY_EVENTS = 1_000_000
    MONTHLY_REPLAYS = 10_000
    TOP_EVENTS = 15

    Day = Struct.new(:date, :events, :kept, :measured, keyword_init: true)

    attr_reader :month, :today

    def initialize(month: nil, today: Date.current, credentials: Rails.application.credentials.mixpanel || {})
      @today = today
      @month = (month || today).beginning_of_month
      @event_allowance = (credentials[:monthly_events].presence || MONTHLY_EVENTS).to_i
      @replay_allowance = (credentials[:monthly_replays].presence || MONTHLY_REPLAYS).to_i
    end

    class << self
      def parse_month(value)
        Date.strptime(value.to_s, "%Y-%m") if value.to_s.match?(/\A\d{4}-\d{2}\z/)
      rescue Date::Error
        nil
      end
    end

    def dates = month..month.end_of_month
    def current? = month == today.beginning_of_month
    def previous_month = month.prev_month
    def next_month = (month.next_month unless current? || month > today)

    # A day not synced yet stays nil, or it would read as one without events.
    def days
      @days ||= dates.map do |date|
        if (volume = volumes[date])
          Day.new(
            date: date,
            events: volume.events,
            kept: volume.kept,
            measured: true
          )
        elsif (count = stored_counts[date])
          Day.new(date: date, events: count, kept: count, measured: false)
        end
      end
    end

    def synced_days = days.compact
    def synced_through = synced_days.last&.date
    def estimated? = synced_days.any? { |day| !day.measured }

    def events
      Quota::Limit.new(
        label: "Events this month",
        limit: @event_allowance,
        used: synced_days.sum(&:events),
        window: window,
        note: "Every event Mixpanel received, its own bookkeeping and other hosts' included."
      )
    end

    def replays
      Quota::Limit.new(
        label: "Session replays this month",
        limit: @replay_allowance,
        used: replay_ids.size,
        window: window,
        note: "Each replay once, however many days it runs into."
      )
    end

    def projected_events
      return events.used unless current?
      return if synced_through.nil?

      elapsed = (synced_through - month).to_i + 1
      (events.used.fdiv(elapsed) * dates.count).round
    end

    def over_by_month_end?
      projected_events.to_i > @event_allowance
    end

    # The names behind the month's volume, most first, with whether this app
    # keeps them, so what to stop sending is easy to see.
    def top_events(limit: TOP_EVENTS)
      volumes.values.flat_map(&:event_counts).each_with_object(Hash.new(0)) do |pair, totals|
        totals[pair["name"]] += pair["count"]
      end
        .sort_by { |name, count| [-count, name] }.first(limit)
        .map { |name, count| [name, count, !Event::SKIPPED.include?(name)] }
    end

    private

    def window
      current? ? "#{month.strftime("%B")} so far" : month.strftime("%B %Y")
    end

    def volumes
      @volumes ||= DailyVolume.where(:_id.gte => month, :_id.lte => month.end_of_month).to_a.index_by(&:date)
    end

    def stored_counts
      stored_days.transform_values { |row| row["count"] }
    end

    # An event's own date can be the day after its export's, which would count
    # it twice.
    def stored_days
      @stored_days ||= Event.collection.aggregate([
        {
          "$match" => {
            "time" => {
              "$gte" => month.in_time_zone("UTC").to_time,
              "$lt" => month.next_month.in_time_zone("UTC").to_time
            }
          }
        },
        {
          "$group" => {
            "_id" => {"$dateTrunc" => {"date" => "$time", "unit" => "day"}},
            "count" => {"$sum" => 1},
            "replay_ids" => {"$addToSet" => "$replay_id"}
          }
        }
      ]).to_h { |row| [row["_id"].utc.to_date, row] }.except(*volumes.keys)
    end

    def replay_ids
      measured = volumes.values.flat_map(&:replay_ids)
      unmeasured = stored_days.values.flat_map do |row|
        row["replay_ids"].compact
      end
      (measured + unmeasured).uniq
    end
  end
end
