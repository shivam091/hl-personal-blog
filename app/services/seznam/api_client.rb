# encoding: UTF-8

module Seznam
  # A key belongs to one site, so no call names it.
  class ApiClient
    BASE_URL = "https://reporter.seznam.cz/wm-api/"
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    # Any faster would pass Seznam's limit of 100 calls a minute.
    PACE = 0.65
    ATTEMPTS = 3
    RETRY_WAIT = 10
    TRANSIENT = [nil, 429, 502, 503].freeze
    # Past year 5000 in seconds, so a number this big can only be milliseconds.
    # Seznam's docs don't say which it sends.
    MILLISECONDS_FROM = 100_000_000_000
    NOT_CONFIGURED = "No Seznam API key configured (credentials seznam.api_key)"
    NOT_READY = "Seznam hasn't gathered the site's data yet, which takes a while after it's added"

    class Error < ApiError; end

    class << self
      def parse_date(value)
        Date.iso8601(value.to_s.first(10))
      rescue Date::Error
        nil
      end

      # A page never crawled or indexed can come as zero, which would read as 1970.
      def parse_time(value)
        number = value.to_i
        return unless number.positive?

        Time.zone.at(number >= MILLISECONDS_FROM ? number / 1000 : number)
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:api_key, :connection, :pace, :sleeper, :clock)
      @api_key = options.fetch(:api_key) do
        Rails.application.credentials.dig(:seznam, :api_key)
      end
      @connection = options[:connection]
      @pace = options.fetch(:pace, PACE)
      @sleeper = options.fetch(:sleeper) { ->(seconds) { sleep(seconds) } }
      @clock = options.fetch(:clock) do
        -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      end
    end

    def setup_problem
      NOT_CONFIGURED if @api_key.blank?
    end

    def get(path, params = {})
      attempt = 1
      begin
        request { connection.get(path, params.merge(key: @api_key)) }
      rescue Error => e
        raise if attempt >= ATTEMPTS || !TRANSIENT.include?(e.status)

        @sleeper.call(RETRY_WAIT * attempt)
        attempt += 1
        retry
      end
    end

    # Not tried again, since one that timed out may still have counted
    # toward the day's limit.
    def post(path, params = {})
      request do
        connection.post(path) do |call|
          call.params.update(params.merge(key: @api_key))
        end
      end
    end

    private

    def request
      wait_turn
      body = yield.body
      JSON.parse(body) if body.present?
    rescue Faraday::Error => e
      raise Error.new(error_message(e), status: e.response_status)
    rescue JSON::ParserError
      raise Error, "Seznam's answer wasn't JSON"
    end

    def wait_turn
      if @last_started
        remaining = @last_started + @pace - @clock.call
        @sleeper.call(remaining) if remaining.positive?
      end
      @last_started = @clock.call
    end

    # Redacted, as Faraday's own message names the URL, key and all.
    def error_message(error)
      details = JSON.parse(error.response_body.to_s)
      message = details.values_at("title", "detail", "description").compact_blank.join(": ") if details.is_a?(Hash)
      if message.present?
        "#{message} (HTTP #{error.response_status})"
      else
        ExternalCall.redact_urls(error.message)
      end
    rescue JSON::ParserError
      ExternalCall.redact_urls(error.message)
    end

    def connection
      @connection ||= Faraday.new(
        url: BASE_URL,
        headers: {
          "Accept" => "application/json",
          "User-Agent" => "harshal-ladhe-backend seznam sync"
        },
        request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
      ) do |faraday|
        faraday.use ExternalCallRecorder, service: "Seznam Webmaster"
        faraday.response :raise_error
      end
    end
  end
end
