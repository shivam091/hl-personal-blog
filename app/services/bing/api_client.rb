# encoding: UTF-8

module Bing
  # Its own client rather than Google's, as Webmaster Tools takes the key as
  # a parameter and wraps every answer in "d".
  class ApiClient
    BASE_URL = "https://ssl.bing.com/webmaster/api.svc/json/"
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    NOT_CONFIGURED = "Bing Webmaster API key not configured (credentials bing.api_key)"
    # .NET's DateTime.MinValue, which Bing sends for a date it doesn't have.
    EARLIEST = Time.utc(1990)

    class Error < ApiError
      # Bing's answer to too many calls too fast, which says nothing about
      # the URL or the key, only that it's time to stop for a while.
      def throttled?
        message.include?("ThrottleHost")
      end
    end

    class << self
      # Bing names a site by the URL it was added under, with its trailing
      # slash, and finds nothing under any other spelling.
      def site_url
        Rails.application.credentials.dig(:bing, :site_url).presence ||
          ("#{Blog.url}/" if Blog.url)
      end

      # Bing sends .NET's "/Date(1316156400000-0700)/", which no date parser
      # here reads.
      def parse_time(value)
        match = value.to_s.match(%r{\A/Date\((-?\d+)([+-]\d{4})?\)/\z})
        return unless match

        time = Time.at(match[1].to_i / 1000r).utc
        return if time < EARLIEST

        offset = match[2]
        offset ? time.getlocal("#{offset[0, 3]}:#{offset[3, 2]}") : time
      end

      # The day as Bing meant it, in its own offset, so midnight Pacific
      # isn't read as the evening before.
      def parse_date(value)
        parse_time(value)&.to_date
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:api_key, :connection)
      @api_key = options.fetch(:api_key) do
        Rails.application.credentials.dig(:bing, :api_key)
      end
      @connection = options[:connection]
    end

    def configured?
      @api_key.present?
    end

    def get(method, params = {})
      request { connection.get(method, params.merge(apikey: @api_key)) }
    end

    def post(method, body)
      request do
        connection.post(
          "#{method}?#{URI.encode_www_form(apikey: @api_key)}",
          body.to_json,
          "Content-Type" => "application/json; charset=utf-8"
        )
      end
    end

    private

    def request
      body = yield.body
      body.present? ? JSON.parse(body)["d"] : nil
    rescue Faraday::Error => e
      raise Error.new(error_message(e), status: e.response_status)
    rescue JSON::ParserError => e
      raise Error, e.message
    end

    # Bing explains a refusal in the body ({"ErrorCode": 3, "Message":
    # "InvalidApiKey"}); the status line alone says only "400".
    # Redacted, as Faraday's own message names the URL, key and all.
    def error_message(error)
      details = JSON.parse(error.response_body.to_s)
      message = details["Message"] if details.is_a?(Hash)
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
          "User-Agent" => "harshal-ladhe-backend bing sync"
        },
        request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
      ) do |faraday|
        faraday.use ExternalCallRecorder, service: "Bing Webmaster"
        faraday.response :raise_error
      end
    end
  end
end
