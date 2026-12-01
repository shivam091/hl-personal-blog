# encoding: UTF-8

module Yandex
  # Webmaster's API takes only a token a person approved, so someone has to
  # fetch a code in the browser once; after that the token renews itself.
  class OauthClient
    BASE_URL = "https://oauth.yandex.com/"
    # Yandex's own page that shows the code, so the app needs no callback.
    REDIRECT_URI = "https://oauth.yandex.com/verification_code"
    READ_TIMEOUT = 30
    NOT_CONFIGURED = "Yandex app not configured (credentials yandex.client_id and yandex.client_secret)"

    def initialize(options = {})
      options.assert_valid_keys(:client_id, :client_secret, :connection)
      @client_id = options.fetch(:client_id) do
        Rails.application.credentials.dig(:yandex, :client_id)
      end
      @client_secret = options.fetch(:client_secret) do
        Rails.application.credentials.dig(:yandex, :client_secret)
      end
      @connection = options[:connection]
    end

    def configured?
      @client_id.present? && @client_secret.present?
    end

    def authorize_url
      "#{BASE_URL}authorize?#{URI.encode_www_form(response_type: "code", client_id: @client_id, redirect_uri: REDIRECT_URI)}"
    end

    # A device each, as Yandex otherwise gives every environment one shared
    # token, and renewing it in one could cut the other off.
    def exchange(code)
      request(
        grant_type: "authorization_code",
        code: code,
        device_id: "harshal-ladhe-backend-#{Rails.env}",
        device_name: "harshal-ladhe-backend (#{Rails.env})"
      )
    end

    def refresh(refresh_token)
      request(grant_type: "refresh_token", refresh_token: refresh_token)
    end

    private

    def request(params)
      raise ApiClient::Error, NOT_CONFIGURED unless configured?

      body = connection.post(
        "token",
        URI.encode_www_form(params.merge(client_id: @client_id, client_secret: @client_secret)),
        "Content-Type" => "application/x-www-form-urlencoded"
      ).body
      answer = JSON.parse(body)
      raise ApiClient::Error, "Yandex sent no token" if answer["access_token"].blank?

      answer
    rescue Faraday::Error => e
      raise ApiClient::Error.new(error_message(e), status: e.response_status)
    # Without the parser's own message, which quotes the body, token and all.
    rescue JSON::ParserError
      raise ApiClient::Error, "Yandex's token answer wasn't JSON"
    end

    def error_message(error)
      details = JSON.parse(error.response_body.to_s)
      message = [details["error"], details["error_description"]].compact_blank.join(": ")
      if message.present?
        "#{message} (HTTP #{error.response_status})"
      else
        error.message
      end
    rescue JSON::ParserError
      error.message
    end

    def connection
      @connection ||= Faraday.new(
        url: BASE_URL,
        headers: {
          "Accept" => "application/json",
          "User-Agent" => "harshal-ladhe-backend yandex sync"
        },
        request: {
          open_timeout: ConnectRetry::OPEN_TIMEOUT,
          timeout: READ_TIMEOUT
        }
      ) do |faraday|
        faraday.use ExternalCallRecorder, service: "Yandex sign-in"
        # Inside the recorder, so a call that got through isn't counted as failed.
        faraday.use ConnectRetry
        faraday.response :raise_error
      end
    end
  end
end
