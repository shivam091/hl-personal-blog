# encoding: UTF-8

# The syncs run unattended, and the daily digest can arrive up to a day after
# one fails; a device subscribed here hears of it as it happens.
class PushSubscription
  include Mongoid::Document
  include Mongoid::Timestamps

  SERVICE = "Web Push"
  # A failure still matters a day late, but by then the digest has said so.
  TTL = 1.day.to_i
  # Enough to tell a failure apart, short enough for a lock screen.
  BODY_LENGTH = 140
  # First match wins, so Edge and Opera come before the Chrome they also claim to be.
  BROWSERS = {"Edg/" => "Edge", "OPR/" => "Opera", "Firefox/" => "Firefox", "Chrome/" => "Chrome", "Safari/" => "Safari"}.freeze
  SYSTEMS = {"Android" => "Android", "iPhone" => "iPhone", "iPad" => "iPad", "Mac OS X" => "macOS", "Windows" => "Windows",
             "CrOS" => "ChromeOS", "Linux" => "Linux"}.freeze

  field :endpoint, type: String
  field :p256dh, type: String
  field :auth, type: String
  field :user_agent, type: String
  field :last_sent_at, type: Time

  index({endpoint: 1}, unique: true)

  # The browser hands over its push service's URL, so only https is taken,
  # to keep the server from being pointed at anything else.
  validates :endpoint, presence: true, uniqueness: true, format: {with: %r{\Ahttps://\S+\z}}
  validates :p256dh, :auth, presence: true

  class << self
    # Unset keys leave the page explaining how to set them, rather than failing.
    def configured?
      public_key.present? && private_key.present?
    end

    def public_key
      vapid[:public_key].to_s
    end

    # Never raises, since a sync reporting its failure mustn't fail again
    # over a device that can't be reached.
    def notify(title:, body:, path:, tag: nil)
      return 0 unless configured?

      message = {title: title, body: body.to_s.truncate(BODY_LENGTH), path: path, tag: tag}.compact.to_json
      all.to_a.count { |subscription| subscription.deliver(message) }
    rescue StandardError => e
      Rails.logger.error("Push notification failed: #{e.class}: #{e.message}")
      0
    end

    def vapid_options
      # Apple's push service turns away a push without a contact.
      {public_key: public_key, private_key: private_key, subject: "mailto:#{SyncMailer.notify_to}"}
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
    response = WebPush.payload_send(message: message, endpoint: endpoint, p256dh: p256dh, auth: auth,
      vapid: self.class.vapid_options, ttl: TTL, urgency: "high")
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

  def device
    browser = BROWSERS.find { |marker, _| user_agent.to_s.include?(marker) }&.last
    system = SYSTEMS.find { |marker, _| user_agent.to_s.include?(marker) }&.last
    [browser, system].compact.join(" on ").presence || "Unknown device"
  end

  private

  # The origin only: the rest of the endpoint names this device to its push
  # service, and stored calls are shown to anyone who can open the admin.
  def record_call(started, **attributes)
    ExternalCall.record(service: SERVICE, http_method: "POST", url: URI.join(endpoint, "/").to_s,
      duration_ms: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000, **attributes)
  end
end
