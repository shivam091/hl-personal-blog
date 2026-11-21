# encoding: UTF-8

module Mixpanel
  # How many events Mixpanel received on a day, as its export held them,
  # before this app leaves any out. Mixpanel bills its own bookkeeping and
  # other hosts' hits (a local run, a preview) like any event, so the plan's
  # allowance is measured against this rather than the events stored.
  class DailyVolume
    include Mongoid::Document
    include Mongoid::Timestamps::Updated

    # Apart from the blog's live database, so Mixpanel's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :mixpanel

    field :_id, type: Date, overwrite: true
    field :events, type: Integer, default: 0
    # So what Mixpanel bills for but the blog has no use for can be seen.
    field :kept, type: Integer, default: 0
    # Pairs rather than a hash, since Mixpanel's own names start with "$",
    # which a field name can't safely.
    field :event_counts, type: Array, default: []
    # Replays are billed apart from events, once each however many days
    # they run into, so their ids are kept to count each once a month.
    field :replay_ids, type: Array, default: []

    class << self
      def record(date, raw_events, kept:)
        names = raw_events.map do |raw|
          raw["event"].to_s.presence || "(unnamed)"
        end.tally
          .sort_by { |name, count| [-count, name] }.map do |name, count|
            {"name" => name, "count" => count}
          end
        replays = raw_events.filter_map do |raw|
          raw.dig("properties", "$mp_replay_id").presence
        end.uniq
        new(
          _id: date,
          events: raw_events.size,
          kept: kept,
          event_counts: names,
          replay_ids: replays,
          updated_at: Time.current
        ).upsert
      end
    end

    def date = _id
  end
end
