# encoding: UTF-8

# A slow or refused call to Google, the blog's feed and sitemap or an IP lookup
# would otherwise leave at most a log line. Kept so what was asked of whom, and
# how it went, can be reviewed afterwards.
class ExternalCall
  include Mongoid::Document
  include Mongoid::Timestamps::Created
  include UpcaseAttribute

  # One Google client serves many APIs, so they're told apart by host and
  # path. First match wins, so narrower prefixes come first.
  SERVICES = {
    "oauth2.googleapis.com" => "Google sign-in",
    "searchconsole.googleapis.com" => "Search Console",
    "www.googleapis.com/pagespeedonline" => "PageSpeed Insights",
    "chromeuxreport.googleapis.com" => "Chrome UX Report",
    "safebrowsing.googleapis.com" => "Safe Browsing",
    "recaptchaenterprise.googleapis.com" => "reCAPTCHA",
    "www.google.com/recaptcha" => "reCAPTCHA"
  }.freeze
  # Credentials can ride in the query string, and a stored URL is shown to
  # anyone who can open the admin.
  SECRET_PARAMS = %w[key token access_token secret api_key apikey].freeze
  FILTERED = "[FILTERED]"
  # Enough to hold Google's explanation of a refusal without storing a page.
  MAX_ERROR_BODY = 1_000

  field :service, type: String
  field :http_method, type: String
  field :url, type: String
  field :host, type: String
  # Nil when no response came back, as on a timeout.
  field :status, type: Integer
  field :duration_ms, type: Float
  field :response_size, type: Integer
  field :error, type: String
  field :error_body, type: String

  # Sorts carry an _id tiebreaker, which an index without it can't serve.
  index({created_at: -1, _id: 1})
  index({service: 1, created_at: -1})
  index({duration_ms: -1, _id: 1})

  upcase_attributes! :http_method

  validates :service, :http_method, :url, presence: true

  def to_s
    "#{http_method} #{service}"
  end

  def failed?
    status.nil? || status >= 400
  end

  class << self
    # Recording must never be why a call fails, so a write error is only logged.
    def record(service:, http_method:, url:, error: nil, **attributes)
      url = redact(url.to_s)
      create!(
        service: service || service_for(url),
        http_method: http_method,
        url: url,
        host: URI.parse(url).host,
        error: redact_urls(error),
        **attributes
      )
    rescue StandardError => e
      Rails.logger.warn("Couldn't record the external call to #{url}: #{e.class}: #{e.message}")
      nil
    end

    def service_for(url)
      uri = URI.parse(url.to_s)
      address = "#{uri.host}#{uri.path}"
      SERVICES.find { |prefix, _| address.start_with?(prefix) }&.last ||
        uri.host
    rescue URI::InvalidURIError
      url
    end

    def services
      (SERVICES.values + distinct(:service)).compact.uniq.sort
    end

    # Faraday names the URL it called in an error's message, key and all, and
    # that message is kept here and on the sync that hit it.
    # Punctuation after a URL ends the sentence, not the key.
    def redact_urls(text)
      text&.gsub(%r{https?://[^\s"'<>]+}) do |found|
        trailing = found[/[.,;:!?)\]]+\z/].to_s
        redact(found.delete_suffix(trailing)) + trailing
      end
    end

    # For calls recorded before errors were redacted, and other collections
    # that keep an error of their own.
    def redact_stored(model = self)
      model.where(error: %r{https?://}).only(:error).each.count do |record|
        redacted = redact_urls(record.error)
        record.set(error: redacted) if redacted != record.error
      end
    end

    def redact(url)
      uri = URI.parse(url)
      return url if uri.query.blank?

      params = URI.decode_www_form(uri.query).map do |name, value|
        [name, SECRET_PARAMS.include?(name.downcase) ? FILTERED : value]
      end
      uri.query = URI.encode_www_form(params)
      uri.to_s
    rescue URI::InvalidURIError, ArgumentError
      url
    end
  end
end
