# encoding: UTF-8

module Mixpanel
  # Days are synced over and over, since Mixpanel takes events late and
  # repeats some, so a rerun must not count one twice. One Mixpanel has since
  # dropped stays, as no other copy of it is left.
  class SyncService
    extend Callable

    # Mixpanel accepts events sent up to days late (a phone back online), so
    # recent days are fetched again.
    DEFAULT_DAYS = 3
    # One export query per day against 60 an hour for the project, leaving
    # room for Mixpanel's own reports and a rerun.
    MAX_DAYS = 45
    BATCH = 500

    def initialize(days: DEFAULT_DAYS, to: Date.current, client: Client.new, host: Blog.host, quota: Quota.new)
      @days = days.to_i.clamp(1, MAX_DAYS)
      # Mixpanel's days are UTC, and it refuses one it hasn't reached, as today
      # is in India until 05:30. What's happened since midnight here is in
      # its day before.
      @to = [to, Time.current.utc.to_date].min
      @client = client
      @host = host
      @quota = quota
    end

    def call
      result = SyncResult.empty
      unless @client.configured?
        return result.tap { result.errors << Client::NOT_CONFIGURED }
      end

      synced = SyncLock.hold("mixpanel") do
        sessions = Set.new
        # Inside the lock, so two syncs can't both count the same queries as theirs.
        affordable_dates(result).each do |date|
          sessions.merge(sync_day(date, @client.export(date), result))
        rescue Client::Error => e
          result.errors << "Mixpanel #{date.iso8601}: #{e.message}"
          # A refused login refuses every later day too, and a limit still
          # hit after every retry won't lift within this run.
          break if [401, 403, 429].include?(e.status)
        end
        Session.rebuild(sessions, result)
      end
      result.errors << "Mixpanel: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    # Newest first, since they change most and the older ones come round
    # again in a later sync.
    def affordable_dates(result)
      dates = ((@to - (@days - 1))..@to).to_a
      left = @quota.exports_left
      return dates if left >= dates.size

      result.errors << if left.zero?
        "Mixpanel: no export queries left this hour (see the Mixpanel quota page), so nothing was synced"
      else
        "Mixpanel: only #{left} export queries left this hour, so only the last #{left} of #{dates.size} days were synced"
      end
      dates.last(left)
    end

    # Returns the repeats' session ids too, so those sessions are rebuilt without
    # them.
    def sync_day(date, raw_events, result)
      documents = raw_events.filter_map do |raw|
        attributes = Event.attributes_from_export(raw, date, host: @host)
        stable(Event.slim(Event.new(attributes).as_document)) if attributes
      end
      # Mixpanel's export can hold an event twice; its insert id says so.
      documents = first_per_session(documents.index_by do |document|
        document["_id"]
      end.values)
      documents = signed(documents)

      documents.each_slice(BATCH) do |batch|
        outcome = Event.collection.bulk_write(
          batch.map do |document|
            {
              replace_one: {
                filter: {_id: document["_id"]},
                replacement: document,
                upsert: true
              }
            }
          end,
          ordered: false
        )
        result.created += outcome.upserted_count
        result.updated += outcome.modified_count
        result.unchanged += outcome.matched_count - outcome.modified_count
      end

      touched = documents.filter_map { |document| document["session_id"] }
      # An empty export is more likely Mixpanel not having the day ready than a
      # day without events, so its volume isn't recorded as none.
      return touched if raw_events.empty?

      DailyVolume.record(date, raw_events, kept: documents.size)
      return touched if documents.empty?

      # Only what Mixpanel still sends and the rules above leave out, such as a
      # form's later sights stored before its first one arrived late; kept, they
      # would count twice.
      left_out = raw_events.map do |raw|
        Event.insert_id(raw["event"].to_s, raw["properties"] || {})
      end - documents.map { |document| document["_id"] }
      repeats = Event.where(:_id.in => left_out)
      repeat_sessions = repeats.distinct(:session_id)
      # Counted as updated: the day changed, though nothing was written.
      result.updated += repeats.delete_all

      touched + repeat_sessions
    rescue Mongo::Error => e
      result.errors << "Mixpanel #{date.iso8601}: not stored (#{e.message})"
      []
    end

    # Only the earliest of an event kept once per session, for each value of
    # the property that tells its kinds apart; the same each sync, so a
    # resync drops the rest.
    def first_per_session(documents)
      seen = Set.new
      documents.sort_by { |document| [document["time"].to_f, document["_id"]] }.select do |document|
        prop = Event::ONCE_PER_SESSION[document["name"]]
        prop.nil? ||
          seen.add?([document["name"], document["session_id"], document.dig("props", prop)])
      end
    end

    # The export doesn't know a likely bot, so its sign is carried over, or each sync would take it off and count the
    # event as changed.
    def signed(documents)
      signs = Session.likely_bots.where(:_id.in => documents.filter_map do |document|
        document["session_id"]
      end.uniq).pluck(:_id, :bot_sign).to_h
      documents.map do |document|
        if signs.key?(document["session_id"])
          stable(document.merge("bot_sign" => signs[document["session_id"]]))
        else
          document
        end
      end
    end

    # MongoDB stores _id first and compares a replacement field by field in
    # order, so an unchanged event only reads as unchanged in that order.
    def stable(document)
      {"_id" => document["_id"]}.merge(document.except("_id").sort.to_h)
    end
  end
end
