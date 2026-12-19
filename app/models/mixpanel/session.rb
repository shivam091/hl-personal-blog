# encoding: UTF-8

module Mixpanel
  # One visit, by the session id the blog registers on every event, put
  # together from its events after each sync: where it came from, the pages
  # it went through in order, how they were read and what was done on them.
  # Built rather than synced, so a session that runs past midnight, or whose
  # events arrive days late, is whole once its last event is in.
  class Session
    include Mongoid::Document

    # Apart from the blog's live database, so Mixpanel's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :mixpanel

    # Over this long, active or a second page, or anything worth counting
    # done, and a visit was more than a glance, as GA judged an engaged one.
    ENGAGED_SECONDS = 10
    # In the order they're worth, so the ones that matter most are read first.
    CONVERSIONS = {
      "newsletter" => ["Subscribed to the newsletter", "newsletter_form_submitted"],
      "contact" => ["Sent a message", "contact_form_submitted"],
      "resume" => ["Downloaded the résumé", "download_resume"],
      "contact_link" => ["Followed a contact link", "contact_link_clicked"],
      "share" => ["Shared a page", "share"],
      "sandbox" => ["Downloaded or opened a sandbox", %w[sandbox_download sandbox_open_external]],
      "copy" => ["Copied from an entry", "prose_copy"],
      "search" => ["Searched", %w[view_search_results search_no_results]]
    }.freeze
    # Only these, since the other conversions are signs of interest rather
    # than goals.
    GOALS = %w[newsletter contact resume contact_link].freeze
    ISSUES = {
      Event::RAGE_CLICK => "rage_clicks",
      Event::DEAD_CLICK => "dead_clicks",
      Event::JS_ERROR => "js_errors"
    }.freeze
    # Enough to point at a visit in Mixpanel without the row growing with
    # every recording.
    MAX_REPLAYS = 3

    field :_id, type: String, overwrite: true
    field :date, type: Date
    field :started_at, type: Time
    field :duration_seconds, type: Integer, default: 0
    field :device_id, type: String
    field :distinct_id, type: String
    # Blank until the blog has named the reader, which it does only for a
    # subscriber.
    field :user_id, type: String
    # Which of this device's sessions it is, so the first visit can be told
    # from a return.
    field :number, type: Integer, default: 1
    field :landing_path, type: String
    field :exit_path, type: String
    field :source, type: String
    field :medium, type: String
    field :campaign, type: String
    field :utm, type: Hash, default: {}
    field :referrer, type: String
    field :referring_domain, type: String
    field :search_engine, type: String
    field :country, type: String
    field :city, type: String
    field :browser, type: String
    field :os, type: String
    field :device, type: String
    field :screen, type: String
    field :theme, type: String
    field :prefers_dark, type: Boolean
    field :prefers_reduced_motion, type: Boolean
    field :consent_status, type: String
    field :page_views, type: Integer, default: 0
    field :entries_opened, type: Integer, default: 0
    field :engaged_seconds, type: Integer, default: 0
    field :max_scroll_percent, type: Integer, default: 0
    # Kept on the session, so a visit's path is read without loading its
    # events.
    field :pages, type: Array, default: []
    field :conversions, type: Array, default: []
    field :rage_clicks, type: Integer, default: 0
    field :dead_clicks, type: Integer, default: 0
    field :js_errors, type: Integer, default: 0
    field :poor_vitals, type: Integer, default: 0
    field :search_terms, type: Array, default: []
    field :replay_ids, type: Array, default: []
    field :engaged, type: Boolean, default: false
    field :bot, type: Boolean, default: false
    field :bot_name, type: String
    # The sign rather than a yes, so a wrong call can be traced (see LikelyBot).
    field :bot_sign, type: String

    index({date: 1})
    index({device_id: 1, started_at: 1})
    index({landing_path: 1, date: 1})

    scope :human, -> { where(bot: false, bot_sign: nil) }
    scope :undeclared, -> { where(bot: false) }
    scope :likely_bots, -> { where(bot: false, :bot_sign.ne => nil) }

    class << self
      # Rebuilt whole from every stored event of each, so a session spread
      # over days synced apart comes out the same as one synced at once.
      def rebuild(ids, result = SyncResult.empty)
        ids = ids.compact.uniq
        devices = Set.new
        ids.each_slice(200) do |slice|
          events = Event.where(:session_id.in => slice).order(time: :asc).to_a.group_by(&:session_id)
          # Every event of these left out on a resync: the session goes with them.
          where(:_id.in => slice - events.keys).delete_all
          built = events.filter_map do |id, session_events|
            attributes = Builder.new(id, session_events).attributes
            [id, attributes, slim(new(attributes.merge(_id: id)).as_document)]
          rescue StandardError => e
            result.errors << "Mixpanel session #{id}: #{e.message}"
            nil
          end
          next if built.empty?

          # Replaced whole, so a figure that went away on a resync doesn't
          # linger, and at once, since the database is a round trip away.
          collection.bulk_write(
            built.map do |id, _, document|
              {
                replace_one: {
                  filter: {_id: id},
                  replacement: document,
                  upsert: true
                }
              }
            end,
            ordered: false
          )
          built.each do |id, attributes, _|
            devices << attributes[:device_id]
            sign_events(id, events[id], attributes[:bot_sign])
          end
        rescue Mongo::Error => e
          result.errors << "Mixpanel sessions: #{e.message}"
        end
        number(devices)
        result
      end

      # On the events too, as many figures are counted from them without their session.
      def sign_events(id, events, sign)
        return if events.all? { |event| event.bot_sign == sign }

        scope = Event.where(session_id: id)
        sign ? scope.update_all(bot_sign: sign) : scope.unset(:bot_sign)
      end

      # No field left empty, as for events: a missing one reads back as its
      # default and an empty one only takes room. False and zero stay, since
      # a query for false or zero doesn't match a missing field.
      def slim(document)
        document.reject do |key, value|
          key != "_id" &&
            (value.nil? || (value.respond_to?(:empty?) && value.empty?))
        end
      end

      # A device's sessions counted in order, so one synced late still slots
      # in before the ones that followed it.
      def number(devices)
        rows = where(:device_id.in => devices.compact.to_a).order(device_id: :asc, started_at: :asc).pluck(:device_id, :_id, :number)
        writes = rows.group_by(&:first).each_value.flat_map do |sessions|
          sessions.each.with_index(1).filter_map do |(_, id, number), index|
            {
              update_one: {
                filter: {_id: id},
                update: {"$set" => {number: index}}
              }
            } unless number == index
          end
        end
        collection.bulk_write(writes, ordered: false) if writes.any?
      end
    end

    def returning?
      number > 1
    end

    def bounced?
      !engaged
    end

    def goals
      conversions & GOALS
    end

    def events
      Event.where(session_id: id).order(time: :asc)
    end

    def visitor_id
      device_id || distinct_id
    end

    class Builder
      def initialize(id, events)
        @id = id
        @events = events.sort_by do |event|
          [event.time || Time.zone.at(0), event.id]
        end
      end

      def attributes
        first = @events.first
        start = @events.find { |event| event.name == Event::SESSION_START }
        # Readers are registered a moment into a visit, so the first event
        # with a property says it best.
        known = ->(field) {
          @events.lazy.map { |event| event[field] }.find do |value|
            !value.nil? && value != ""
          end
        }
        pages = SessionPages.new(@events).rows
        counts = @events.map(&:name).tally
        conversions = CONVERSIONS.filter_map do |key, (_, names)|
          key if Array(names).any? { |name| counts[name].to_i.positive? }
        end
        # The form's event is sent on every attempt, so one that only failed isn't a subscription.
        conversions.delete("newsletter") if counts["newsletter_form_submitted"].to_i <= counts["newsletter_form_error"].to_i
        engaged_seconds = pages.sum { |page| page["engaged_seconds"].to_i }
        ended = @events.last.time
        {
          date: first.date,
          started_at: first.time,
          duration_seconds: (ended && first.time ? (ended - first.time).round : 0),
          device_id: known.(:device_id),
          distinct_id: @events.last.distinct_id || known.(:distinct_id),
          user_id: @events.reverse.find do |event|
            event.user_id.present? ||
              event.distinct_id.to_s.start_with?("reader_")
          end&.then { |event| event.user_id || event.distinct_id },
          landing_path: pages.first&.dig("path") || start&.prop(:first_landing_page)&.then do |url|
            URI.parse(url).path rescue nil
          end || first.path,
          exit_path: pages.last&.dig("path") || @events.last.path,
          source: known.(:initial_source),
          medium: start&.prop(:initial_medium),
          campaign: start&.prop(:initial_campaign),
          utm: @events.find { |event| event.utm.present? }&.utm || {},
          referrer: (start || first).referrer || known.(:referrer),
          referring_domain: (start || first).referring_domain || known.(:referring_domain),
          search_engine: known.(:search_engine),
          country: known.(:country),
          city: known.(:city),
          browser: known.(:browser),
          os: known.(:os),
          device: known.(:device),
          screen: known.(:screen),
          theme: known.(:theme),
          prefers_dark: known.(:prefers_dark),
          prefers_reduced_motion: known.(:prefers_reduced_motion),
          consent_status: @events.reverse.find(&:consent_status)&.consent_status,
          page_views: counts[Event::PAGE_VIEW].to_i,
          entries_opened: counts[Event::ENTRY_OPENED].to_i,
          engaged_seconds: engaged_seconds,
          max_scroll_percent: pages.map do |page|
            page["max_scroll_percent"].to_i
          end.max.to_i,
          pages: pages,
          conversions: conversions,
          rage_clicks: counts[Event::RAGE_CLICK].to_i,
          dead_clicks: counts[Event::DEAD_CLICK].to_i,
          js_errors: counts[Event::JS_ERROR].to_i,
          poor_vitals: @events.count do |event|
            Event::WEB_VITALS.include?(event.name) &&
              event.prop(:metric_rating) == "poor"
          end,
          search_terms: @events.filter_map do |event|
            event.prop(:search_term) if event.name.start_with?("view_search_results", "search_no_results")
          end.uniq,
          replay_ids: @events.filter_map(&:replay_id).uniq.first(MAX_REPLAYS),
          engaged: engaged_seconds >= ENGAGED_SECONDS || counts[Event::PAGE_VIEW].to_i >= 2 || conversions.any?,
          bot: @events.any?(&:bot),
          bot_name: @events.find(&:bot_name)&.bot_name
        }.then do |visit|
          visit.merge(bot_sign: (LikelyBot.sign(visit) unless visit[:bot]))
        end
      end
    end
  end
end
