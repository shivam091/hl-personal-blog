# encoding: UTF-8

module Mixpanel
  # One event as Mixpanel received it, slimmed to what a report here reads.
  # Kept whole rather than only added up, so a session can be followed page
  # by page and any figure can be worked out afresh from what happened. The
  # _id is Mixpanel's own insert id, the key Mixpanel itself dedupes on, so
  # however often a day is synced, and however often Mixpanel repeats an
  # event in an export, it is stored once.
  class Event
    include Mongoid::Document

    # Apart from the blog's live database, so Mixpanel's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :mixpanel

    PAGE_VIEW = "page_viewed"
    PAGE_LEAVE = "page_leave"
    SESSION_START = "session_started"
    ENTRY_OPENED = "entry_opened"
    SCROLL_DEPTH = "post_scroll_depth_reached"
    RAGE_CLICK = "$mp_rage_click"
    DEAD_CLICK = "$mp_dead_click"
    JS_ERROR = "js_error"
    # The Core Web Vitals; the blog sends FCP and TTFB too, but PageSpeed
    # measures those for each page, so they aren't kept.
    WEB_VITALS = %w[LCP INP CLS].freeze
    # A reading is only ever looked at for its value, by page and device;
    # who sent it and from where is on the session's other events. Most
    # events stored are readings, so the rest would be most of the data.
    VITAL_FIELDS = %w[_id name date time session_id device_id path device bot props].freeze
    VITAL_PROPS = %w[metric_value metric_rating].freeze
    # Where a visit came from and what it ran on. Only the session reads
    # these, from the first event that has them, so only the events every
    # visit opens with keep them.
    SESSION_FIELDS = %w[referrer referring_domain search_engine initial_source utm city browser os screen theme
      prefers_dark prefers_reduced_motion bot_name].freeze
    SESSION_EVENTS = [SESSION_START, PAGE_VIEW].freeze
    # Read from the page view alone, so they aren't kept again on every other
    # event.
    PAGE_FIELDS = %w[page_title page_type content_group content_category content_tags].freeze
    # Read by nothing here: Mixpanel's copies of the host and path on a page
    # view, the post's own ids and timings, and what the blog sent before it
    # left copies of Mixpanel's own properties out, which older days still
    # hold. The page view's referrer_source too, which a session's source
    # already says for its first page and every later one is internal.
    UNREAD_PROPS = %w[current_domain current_url_path current_url_protocol page_location landing_page page_slug
      post_id entry_id content_type content_source reading_time_ms_est time_on_page_ms time_on_page_seconds drop_off_in_post
      referrer_source].freeze
    # Mixpanel's own bookkeeping, and its heatmap's events: a click on every
    # press, and copies of the page views and leaves the blog sends with more
    # in them. Then what the blog sends for Mixpanel's own reports but
    # nothing here needs: a dwell event its page leaves add up to, and the
    # two diagnostic vitals PageSpeed measures.
    SKIPPED = ["Session Recording Checkpoint", "$mp_click", "$mp_page_leave", "$mp_web_page_view", "$identify", "$create_alias", "$merge",
      "$mp_session_record", "entry_dwell_time_completed", "FCP", "TTFB"].freeze
    # Sent each time it happens, though a report only asks whether a visit
    # did it, by the property named: the newsletter form is in every page's
    # footer, so it is seen on nearly every page.
    ONCE_PER_SESSION = {"newsletter_form_seen" => "form_source"}.freeze
    # Mixpanel's own names for the properties kept on every event, mapped to
    # the field each is stored in. The export uses these raw names, not the
    # labels its CSV and UI show.
    COMMON = {
      "distinct_id" => :distinct_id,
      "$device_id" => :device_id,
      "$user_id" => :user_id,
      "session_id" => :session_id,
      "view_id" => :view_id,
      "current_page_title" => :page_title,
      "page_type" => :page_type,
      "content_group" => :content_group,
      "content_category" => :content_category,
      "initial_source" => :initial_source,
      "$referrer" => :referrer,
      "$referring_domain" => :referring_domain,
      "$search_engine" => :search_engine,
      "mp_country_code" => :country,
      "$city" => :city,
      "$browser" => :browser,
      "$os" => :os,
      "theme" => :theme,
      "consent_status" => :consent_status,
      "$mp_replay_id" => :replay_id
    }.freeze
    UTM = %w[utm_source utm_medium utm_campaign utm_content utm_term utm_id].freeze
    # The labels as well as the raw names, since some exports use them.
    BOT_TYPE = ["$actor_type", "Actor Type", "actor_type"].freeze
    BOT_NAME = ["$actor_name", "Actor Name", "$automation_provider", "Automation Provider"].freeze
    # A crawler that runs the page's script and never says so in a property.
    BOT_AGENT = /bot|crawl|spider|slurp|headless|lighthouse|pagespeed|preview|facebookexternalhit|bingpreview|duckduck/i
    # Enough for an error message, a heading or a title; beyond it a value
    # is a page of text nobody reads here.
    MAX_VALUE = 300
    # Below this a screen is a phone's, as most tablets start at 768.
    PHONE_WIDTH = 600
    TABLET_WIDTH = 1100
    # A tag, classes and an id say which element; the rest of the DOM path
    # Mixpanel sends is kilobytes on every click.
    MAX_CLASSES = 3

    field :_id, type: String, overwrite: true
    field :name, type: String
    field :time, type: Time
    # Not the UTC day of its export, or a view in the early hours here would
    # show a day earlier than in the blog's own counts.
    field :date, type: Date
    field :distinct_id, type: String
    field :device_id, type: String
    field :user_id, type: String
    field :session_id, type: String
    field :view_id, type: String
    field :path, type: String
    field :page_title, type: String
    field :page_type, type: String
    field :content_group, type: String
    field :content_category, type: String
    field :content_tags, type: Array, default: []
    field :referrer, type: String
    field :referring_domain, type: String
    field :initial_source, type: String
    field :search_engine, type: String
    field :utm, type: Hash, default: {}
    field :country, type: String
    field :city, type: String
    field :browser, type: String
    field :os, type: String
    # Named as Search Console names devices, so the two line up.
    field :device, type: String
    field :screen, type: String
    field :theme, type: String
    field :prefers_dark, type: Boolean
    field :prefers_reduced_motion, type: Boolean
    field :consent_status, type: String
    field :replay_id, type: String
    field :bot, type: Boolean, default: false
    field :bot_name, type: String
    # Here as well as on the session, since many figures are counted from events
    # without theirs.
    field :bot_sign, type: String
    # What the event itself says (a scroll depth, a form, an error, the
    # element clicked), whatever its name, so a new event the blog starts
    # sending is kept without a change here.
    field :props, type: Hash, default: {}

    index({date: 1, name: 1})
    index({session_id: 1, time: 1})
    index({path: 1, date: 1})
    index({device_id: 1, time: 1})

    scope :human, -> { where(bot: false, bot_sign: nil) }
    # Only for setting against the blog's own views, which count likely bots too.
    scope :undeclared, -> { where(bot: false) }
    scope :named, ->(*names) { where(:name.in => names.flatten) }

    class << self
      # A day whose export held only hits left out here has no events, but was
      # synced all the same.
      def synced_dates(period)
        (period.apply(all).distinct(:date) | period.apply(DailyVolume, :_id).distinct(:_id)).to_set(&:to_date)
      end

      # Hits from other hosts are left out, since a local run or a preview
      # sends to the same project with the same token.
      def attributes_from_export(raw, date, host: Blog.host)
        name = raw["event"].to_s
        props = raw["properties"] || {}
        return if name.blank? || SKIPPED.include?(name)

        url = props["$current_url"].to_s
        return if host && url.present? && url_host(url) != host

        time = time_of(props)
        attributes = {
          _id: insert_id(name, props),
          name: name,
          date: time&.to_date || date,
          time: time
        }
        COMMON.each { |key, field| attributes[field] = clean(props[key]) }
        attributes.merge!(
          path: path_of(props, url),
          content_tags: tags_of(props["content_tags"]),
          utm: UTM.filter_map do |key|
            [key.delete_prefix("utm_"), clean(props[key])] if props[key].present?
          end.to_h,
          device: device_of(props),
          screen: ("#{props["$screen_width"]}×#{props["$screen_height"]}" if props["$screen_width"].present?),
          prefers_dark: flag(props["prefers_dark"]),
          prefers_reduced_motion: flag(props["prefers_reduced_motion"]),
          props: own_props(props)
        )
        attributes[:referring_domain] = nil if attributes[:referring_domain] == "$direct"
        attributes[:referrer] = nil if attributes[:referrer] == "$direct"
        attributes.merge!(bot_of(props))
        attributes
      end

      # The document as stored: a reading cut to what it's read for, a
      # visit's and a page's details only on the events they're read from,
      # no property nothing reads, and no field left empty, since a missing one
      # reads back as its default and an empty one only takes room.
      def slim(document)
        document = document.slice(*fields.keys)
        if WEB_VITALS.include?(document["name"])
          document = document.slice(*VITAL_FIELDS).merge("props" => document["props"].to_h.slice(*VITAL_PROPS))
        end
        document = document.except(*SESSION_FIELDS) unless SESSION_EVENTS.include?(document["name"])
        document = document.except(*PAGE_FIELDS) unless document["name"] == PAGE_VIEW
        document["props"] = document["props"].except(*UNREAD_PROPS) if document["props"]
        document.reject do |key, value|
          key != "_id" &&
            (value.nil? || (value.respond_to?(:empty?) && value.empty?))
        end
      end

      # Mixpanel puts one on every event its SDKs send; one sent without
      # gets a key from what makes it itself, so a resync still finds it.
      def insert_id(name, props)
        props["$insert_id"].presence ||
          Digest::SHA256.hexdigest([name, props["distinct_id"], props["time"], props["session_id"], props["view_id"]].join("|"))[0, 32]
      end

      def url_host(url)
        URI.parse(url).host
      rescue URI::InvalidURIError
        nil
      end

      private

      # The server sends milliseconds and the browser seconds.
      def time_of(props)
        value = props["time"]
        return unless value.is_a?(Numeric)

        Time.zone.at(value > 100_000_000_000 ? value / 1000.0 : value)
      end

      # The blog's own events name the path; autocaptured ones only carry
      # the URL they happened on.
      def path_of(props, url)
        path = props["path"].presence || props["$pathname"].presence || begin
          URI.parse(url).path.presence
        rescue URI::InvalidURIError
          nil
        end
        return unless path

        path.length > 1 ? path.chomp("/") : path
      end

      def tags_of(value)
        tags = value.is_a?(Array) ? value : value.to_s.split(",")
        tags.map(&:strip).reject { |tag| tag.blank? || tag == "(none)" }
      end

      def device_of(props)
        model = props["$device"].to_s
        os = props["$os"].to_s
        return "tablet" if model.match?(/ipad|tablet/i)
        return "mobile" if model.present? || os.match?(/\A(ios|android)\z/i)

        width = props["$screen_width"].to_i
        return "desktop" if width.zero? || width >= TABLET_WIDTH

        width < PHONE_WIDTH ? "mobile" : "tablet"
      end

      def bot_of(props)
        type = BOT_TYPE.lazy.map { |key| props[key] }.find(&:present?)
        name = BOT_NAME.lazy.map { |key| props[key] }.find(&:present?)
        agent = props["$raw_user_agent"].presence || props["$user_agent"].to_s
        bot = type.to_s.casecmp?("bot") ||
                name.present? ||
                agent.match?(BOT_AGENT)
        {bot: bot, bot_name: (clean(name) || (agent[BOT_AGENT] if bot))}
      end

      def own_props(props)
        kept = props.each_with_object({}) do |(key, value), own|
          if key.start_with?("$", "mp_") ||
            COMMON.key?(key) ||
            UTM.include?(key)
            next
          end
          next if %w[time content_tags prefers_dark prefers_reduced_motion path token].include?(key)
          next if value.nil? || value == ""

          own[key.tr(".", "_")] = value.is_a?(String) ? clean(value) : value
        end
        target = element_of(props)
        kept["element"] = target if target
        kept["href"] = clean(props["$el_attr__href"]) if props["$el_attr__href"].present?
        kept["text"] = clean(props["$el_text"]) if props["$el_text"].present?
        kept["error_message"] ||= clean(props["$error_message"]) if props["$error_message"].present?
        kept
      end

      def element_of(props)
        tag = props["$el_tag_name"].presence
        return unless tag

        classes = Array(props["$el_classes"]).reject(&:blank?).first(MAX_CLASSES).map do |name|
          ".#{name}"
        end.join
        id = "##{props["$el_id"]}" if props["$el_id"].present?
        "#{tag}#{id}#{classes}"
      end

      def flag(value)
        unless value.nil? || value == ""
          ActiveModel::Type::Boolean.new.cast(value)
        end
      end

      def clean(value)
        return if value.nil?

        text = value.to_s.strip
        text.truncate(MAX_VALUE) if text.present?
      end
    end

    def prop(key)
      props[key.to_s]
    end

    # Steps are compared by their order, so one the blog doesn't have would
    # raise an error on the visit's page.
    def engagement_step
      prop(:engagement_step).presence_in(EngagedViews::STEPS.keys)
    end

    # So events of one name can be told apart in a list.
    def detail
      case name
      when PAGE_VIEW then page_title
      when PAGE_LEAVE
        shown = []
        shown << "#{prop(:engaged_seconds)}s engaged" if prop(:engaged_seconds)
        if prop(:max_scroll_percent)
          shown << "#{prop(:max_scroll_percent)}% down"
        end
        shown << (prop(:last_heading).presence && "at ##{prop(:last_heading)}")
        shown << EngagedViews::STEPS[engagement_step]&.downcase
        shown.compact.join(", ")
      when SCROLL_DEPTH then "#{prop(:scroll_percent)}%#{" at ##{prop(:last_heading)}" if prop(:last_heading).present?}"
      when *WEB_VITALS then "#{prop(:metric_value)} (#{prop(:metric_rating)})"
      when RAGE_CLICK, DEAD_CLICK then [prop(:element), prop(:href)].compact.join(" → ")
      when ENTRY_OPENED then prop(:entry_title)
      when SESSION_START then [prop(:first_landing_page), initial_source].compact.join(" from ")
      else
        prop(:error_message) ||
          prop(:search_term) ||
          prop(:event_label) ||
          prop(:destination) ||
          prop(:form_source) ||
          prop(:method)
      end.presence
    end
  end
end
