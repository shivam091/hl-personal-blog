# encoding: UTF-8

module Mixpanel
  # One visit, by the session id the blog registers on every event, put
  # together from its events after each sync: where it came from, the pages
  # it went through in order, how they were read and what was done on them.
  # Built rather than synced, so a session that runs past midnight, or whose
  # events arrive days late, is whole once its last event is in.
  class Session
    include Mongoid::Document

    # Over this long, active or a second page, or anything worth counting
    # done, and a visit was more than a glance, as GA judged an engaged one.
    ENGAGED_SECONDS = 10
    # What a visit can achieve, by the event that says it did, in the order
    # they're worth.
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
    # Conversions that are the blog's goals rather than signs of interest.
    GOALS = %w[newsletter contact resume contact_link].freeze
    ISSUES = {Event::RAGE_CLICK => "rage_clicks", Event::DEAD_CLICK => "dead_clicks", Event::JS_ERROR => "js_errors"}.freeze
    # Enough to point at a visit in Mixpanel without the row growing with
    # every recording.
    MAX_REPLAYS = 3

    field :_id, type: String, overwrite: true
    field :date, type: Date
    field :started_at, type: Time
    field :ended_at, type: Time
    field :duration_seconds, type: Integer, default: 0
    field :device_id, type: String
    field :distinct_id, type: String
    # A subscriber's keyed id, once the blog has named them.
    field :user_id, type: String
    # Which of this device's sessions it is, so the first visit can be told
    # from a return.
    field :number, type: Integer, default: 1
    field :landing_path, type: String
    field :landing_title, type: String
    field :exit_path, type: String
    field :source, type: String
    field :medium, type: String
    field :campaign, type: String
    field :utm, type: Hash, default: {}
    field :referrer, type: String
    field :referring_domain, type: String
    field :search_engine, type: String
    field :country, type: String
    field :region, type: String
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
    field :unique_pages, type: Integer, default: 0
    field :entries_opened, type: Integer, default: 0
    field :engaged_seconds, type: Integer, default: 0
    field :max_scroll_percent, type: Integer, default: 0
    field :events_count, type: Integer, default: 0
    # Name and count pairs, since Mixpanel's own names start with "$",
    # which a key can't.
    field :event_counts, type: Array, default: []
    # In the order visited: path, title, when, and how each was read.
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

    index({date: 1})
    index({device_id: 1, started_at: 1})
    index({landing_path: 1, date: 1})

    scope :human, -> { where(bot: false) }

    class << self
      # Rebuilt whole from every stored event of each, so a session spread
      # over days synced apart comes out the same as one synced at once.
      def rebuild(ids, result = SyncResult.empty)
        ids = ids.compact.uniq
        devices = Set.new
        ids.each_slice(200) do |slice|
          events = Event.where(:session_id.in => slice).order(time: :asc).to_a.group_by(&:session_id)
          slice.each do |id|
            session_events = events[id]
            # Every event of it deleted on a resync: the session went with them.
            next where(_id: id).delete_all if session_events.blank?

            attributes = Builder.new(id, session_events).attributes
            devices << attributes[:device_id]
            # Replaced whole, so a figure that went away on a resync doesn't linger.
            collection.replace_one({_id: id}, new(attributes.merge(_id: id)).as_document, upsert: true)
          rescue StandardError => e
            result.errors << "Mixpanel session #{id}: #{e.message}"
          end
        end
        number(devices)
        result
      end

      # A device's sessions counted in order, so one synced late still slots
      # in before the ones that followed it.
      def number(devices)
        devices.compact.each do |device|
          where(device_id: device).order(started_at: :asc).pluck(:_id, :number).each.with_index(1) do |(id, number), index|
            where(_id: id).update_all(number: index) unless number == index
          end
        end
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

    # Builds a session's figures from its events, oldest first.
    class Builder
      def initialize(id, events)
        @id = id
        @events = events.sort_by { |event| [event.time || Time.zone.at(0), event.id] }
      end

      def attributes
        first = @events.first
        start = @events.find { |event| event.name == Event::SESSION_START }
        # Readers are registered a moment into a visit, so the first event
        # with a property says it best.
        known = ->(field) { @events.lazy.map { |event| event[field] }.find { |value| !value.nil? && value != "" } }
        pages = SessionPages.new(@events).rows
        counts = @events.map(&:name).tally
        conversions = CONVERSIONS.filter_map { |key, (_, names)| key if Array(names).any? { |name| counts[name].to_i.positive? } }
        engaged_seconds = pages.sum { |page| page["engaged_seconds"].to_i }
        ended = @events.last.time
        {
          date: first.date,
          started_at: first.time,
          ended_at: ended,
          duration_seconds: (ended && first.time ? (ended - first.time).round : 0),
          device_id: known.(:device_id),
          distinct_id: @events.last.distinct_id || known.(:distinct_id),
          user_id: @events.reverse.find { |event| event.user_id.present? || event.distinct_id.to_s.start_with?("reader_") }&.then { |event| event.user_id || event.distinct_id },
          landing_path: pages.first&.dig("path") || start&.prop(:first_landing_page)&.then { |url| URI.parse(url).path rescue nil } || first.path,
          landing_title: pages.first&.dig("title"),
          exit_path: pages.last&.dig("path") || @events.last.path,
          source: start&.prop(:initial_source) || known.(:initial_source),
          medium: start&.prop(:initial_medium),
          campaign: start&.prop(:initial_campaign),
          utm: @events.find { |event| event.utm.present? }&.utm || {},
          referrer: (start || first).referrer || known.(:referrer),
          referring_domain: (start || first).referring_domain || known.(:referring_domain),
          search_engine: known.(:search_engine),
          country: known.(:country),
          region: known.(:region),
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
          unique_pages: pages.map { |page| page["path"] }.uniq.size,
          entries_opened: counts[Event::ENTRY_OPENED].to_i,
          engaged_seconds: engaged_seconds,
          max_scroll_percent: pages.map { |page| page["max_scroll_percent"].to_i }.max.to_i,
          events_count: @events.size,
          event_counts: counts.sort_by { |name, count| [-count, name] }.map { |name, count| {"name" => name, "count" => count} },
          pages: pages,
          conversions: conversions,
          rage_clicks: counts[Event::RAGE_CLICK].to_i,
          dead_clicks: counts[Event::DEAD_CLICK].to_i,
          js_errors: counts[Event::JS_ERROR].to_i,
          poor_vitals: @events.count { |event| Event::WEB_VITALS.include?(event.name) && event.prop(:metric_rating) == "poor" },
          search_terms: @events.filter_map { |event| event.prop(:search_term) if event.name.start_with?("view_search_results", "search_no_results") }.uniq,
          replay_ids: @events.filter_map(&:replay_id).uniq.first(MAX_REPLAYS),
          engaged: engaged_seconds >= ENGAGED_SECONDS || counts[Event::PAGE_VIEW].to_i >= 2 || conversions.any?,
          bot: @events.any?(&:bot),
          bot_name: @events.find(&:bot_name)&.bot_name
        }
      end
    end
  end
end
