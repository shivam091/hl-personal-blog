# encoding: UTF-8

# The syncs run unattended, and the daily digest can arrive up to a day after
# one fails; a device subscribed here hears of it as it happens. Each device
# picks its own topics, so a phone can stay quiet while a laptop hears it all.
class PushSubscription
  include Mongoid::Document
  include Mongoid::Timestamps

  SERVICE = "Web Push"
  # A failure still matters a day late, but by then the digest has said so.
  TTL = 1.day.to_i
  # Enough to tell a failure apart, short enough for a lock screen.
  BODY_LENGTH = 140
  # First match wins, so Edge and Opera come before the Chrome they also claim to be.
  BROWSERS = {
    "Edg/" => "Edge",
    "OPR/" => "Opera",
    "Firefox/" => "Firefox",
    "Chrome/" => "Chrome",
    "Safari/" => "Safari"
  }.freeze
  SYSTEMS = {
    "Android" => "Android",
    "iPhone" => "iPhone",
    "iPad" => "iPad",
    "Mac OS X" => "macOS",
    "Windows" => "Windows",
    "CrOS" => "ChromeOS",
    "Linux" => "Linux"
  }.freeze

  Topic = Data.define(:label, :hint, :default)
  # Mail goes out for most of these anyway, so only what wants acting on is on
  # by default; the rest are there for a device that wants the mail's nudge too.
  TOPICS = {
    "sync_failed" => Topic.new(
      label: "Sync failed",
      hint: "A sync that brought nothing in",
      default: true
    ),
    "sync_partial" => Topic.new(
      label: "Sync finished with errors",
      hint: "Some items came in and some didn't",
      default: false
    ),
    "sync_succeeded" => Topic.new(
      label: "Sync succeeded",
      hint: "Every run, several times a day",
      default: false
    ),
    "sync_digest" => Topic.new(
      label: "Daily sync digest",
      hint: "The last 24 hours' syncs, each morning",
      default: false
    ),
    "launch_report" => Topic.new(
      label: "Launch reports",
      hint: "How an entry did on its 7th and 30th day",
      default: false
    ),
    "attention" => Topic.new(
      label: "Needs attention",
      hint: "What the dashboard flags, when it flags anything",
      default: true
    ),
    "monitoring_review" => Topic.new(
      label: "Monitoring review",
      hint: "Saturday's reminder before Monday's clear",
      default: false
    )
  }.freeze

  field :endpoint, type: String
  field :p256dh, type: String
  field :auth, type: String
  field :user_agent, type: String
  # Two phones with the same browser read alike from the user agent, and the
  # browser offers no hardware id, so a name tells them apart.
  field :name, type: String
  field :model, type: String
  field :last_sent_at, type: Time
  # A device stored before topics existed gets these too, so it keeps hearing
  # of failed syncs as it did.
  field :topics, type: Array, default: -> {
    TOPICS.select { |_, topic| topic.default }.keys
  }

  index({endpoint: 1}, unique: true)

  # The browser hands over its push service's URL, so only https is taken,
  # to keep the server from being pointed at anything else.
  validates :endpoint,
            presence: true,
            uniqueness: true,
            format: {with: %r{\Ahttps://\S+\z}},
            reduce: true
  validates :p256dh, :auth, presence: true
  validates :name, length: {maximum: 60}
  validate :topics_known

  class << self
    # Unset keys leave the page explaining how to set them, rather than failing.
    def configured?
      public_key.present? && private_key.present?
    end

    def public_key
      vapid[:public_key].to_s
    end

    # Never raises, since a sync reporting its failure mustn't fail again
    # over a device that can't be reached. The topic is optional because a
    # test has to reach every device, whatever each one ticked.
    def notify(title:, body:, path:, tag: nil, topic: nil)
      return 0 unless configured?

      message = {
        title: title,
        body: body.to_s.truncate(BODY_LENGTH),
        path: path,
        tag: tag
      }.compact.to_json

      # Filtered here rather than in the query, which wouldn't see the default
      # of a device stored before topics existed.
      all.to_a.select do |subscription|
        topic.nil? || subscription.wants?(topic)
      end.count { |subscription| subscription.deliver(message) }
    rescue StandardError => e
      Rails.logger.error("Push notification failed: #{e.class}: #{e.message}")
      0
    end

    def vapid_options
      # Apple's push service turns away a push without a contact.
      {
        public_key: public_key,
        private_key: private_key,
        subject: "mailto:#{SyncMailer.notify_to}"
      }
    end

    private

    def private_key
      vapid[:private_key].to_s
    end

    def vapid
      Rails.application.credentials.web_push || {}
    end
  end

  # Unsubscribed or expired devices are dropped, since their push service
  # will refuse every push from now on.
  def deliver(message)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = WebPush.payload_send(
      message: message,
      endpoint: endpoint,
      p256dh: p256dh,
      auth: auth,
      vapid: self.class.vapid_options,
      ttl: TTL,
      urgency: "high"
    )
    record_call(started, status: response.code.to_i)
    set(last_sent_at: Time.current)
    true
  rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription => e
    record_call(started, status: e.response.code.to_i, error: e.message)
    destroy
    false
  rescue WebPush::Error, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, SocketError => e
    record_call(started, status: (e.response.code.to_i if e.respond_to?(:response)), error: e.message)
    Rails.logger.warn("Push to #{device} failed: #{e.message}")
    false
  end

  def wants?(topic)
    Array(topics).include?(topic.to_s)
  end

  def device
    browser = BROWSERS.find { |marker, _| user_agent.to_s.include?(marker) }&.last
    system = SYSTEMS.find { |marker, _| user_agent.to_s.include?(marker) }&.last
    [[browser, system].compact.join(" on ").presence || "Unknown device", (" (#{model})" if model.present?)].join
  end

  def label
    name.presence || device
  end

  # The page finds its own row by this, so the endpoint, which names the
  # device to its push service, stays out of the HTML.
  def endpoint_digest
    Digest::SHA256.hexdigest(endpoint.to_s)
  end

  private

  def topics_known
    errors.add(:topics, "include one that isn't known") if (Array(topics) - TOPICS.keys).any?
  end

  # The origin only: the rest of the endpoint names this device to its push
  # service, and stored calls are shown to anyone who can open the admin.
  def record_call(started, **attributes)
    ExternalCall.record(
      service: SERVICE,
      http_method: "POST",
      url: URI.join(endpoint, "/").to_s,
      duration_ms: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000,
      **attributes
    )
  end
end
