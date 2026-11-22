# encoding: UTF-8

module Mixpanel
  # Days are synced over and over, since Mixpanel takes events late, repeats
  # some and deletes others, so a rerun must neither count one twice nor keep
  # one Mixpanel has dropped.
  class SyncService
    # Mixpanel accepts events sent up to days late (a phone back online), so
    # recent days are fetched again.
    DEFAULT_DAYS = 3
    # One export query per day against 60 an hour for the project, leaving
    # room for Mixpanel's own reports and a rerun.
    MAX_DAYS = 45
    BATCH = 500

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(days: DEFAULT_DAYS, to: Date.current, client: Client.new, host: Blog.host, quota: Quota.new)
      @days = days.to_i.clamp(1, MAX_DAYS)
      @to = to
      @client = client
      @host = host
      @quota = quota
    end

    def call
      result = SyncResult.empty
      return result.tap { result.errors << Client::NOT_CONFIGURED } unless @client.configured?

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

    # The session ids touched, including those of events removed, so their
    # sessions are rebuilt without them.
    def sync_day(date, raw_events, result)
      documents = raw_events.filter_map do |raw|
        attributes = Event.attributes_from_export(raw, date, host: @host)
        stable(Event.slim(Event.new(attributes).as_document)) if attributes
      end
      # Mixpanel's export can hold an event twice; its insert id says so.
      documents = first_per_session(documents.index_by { |document| document["_id"] }.values)

      documents.each_slice(BATCH) do |batch|
        outcome = Event.collection.bulk_write(batch.map { |document| {replace_one: {filter: {_id: document["_id"]}, replacement: document, upsert: true}} }, ordered: false)
        result.created += outcome.upserted_count
        result.updated += outcome.modified_count
        result.unchanged += outcome.matched_count - outcome.modified_count
      end

      touched = documents.filter_map { |document| document["session_id"] }
      # An empty export is more likely Mixpanel not having the day ready than
      # every event of it deleted, so nothing stored is dropped on its word.
      return touched if raw_events.empty?

      DailyVolume.record(date, raw_events, kept: documents.size)
      return touched if documents.empty?

      kept = documents.map { |document| document["_id"] }
      gone = exported_for(date).where(:_id.nin => kept)
      gone_sessions = gone.distinct(:session_id)
      # Counted as updated: the day changed, though nothing was written.
      result.updated += gone.delete_all

      touched + gone_sessions
    rescue Mongo::Error => e
      result.errors << "Mixpanel #{date.iso8601}: not stored (#{e.message})"
      []
    end

    # An export's UTC day covers only part of two days here, so going by date
    # would drop events that belong to another export.
    def exported_for(date)
      Event.any_of({time: date.in_time_zone("UTC").all_day}, {time: nil, date: date})
    end

    # Only the earliest of an event kept once per session, for each value of
    # the property that tells its kinds apart; the same each sync, so a
    # resync drops the rest as gone.
    def first_per_session(documents)
      seen = Set.new
      documents.sort_by { |document| [document["time"].to_f, document["_id"]] }.select do |document|
        prop = Event::ONCE_PER_SESSION[document["name"]]
        prop.nil? || seen.add?([document["name"], document["session_id"], document.dig("props", prop)])
      end
    end

    # MongoDB stores _id first and compares a replacement field by field in
    # order, so an unchanged event only reads as unchanged in that order.
    def stable(document)
      {"_id" => document["_id"]}.merge(document.except("_id").sort.to_h)
    end
  end
end
