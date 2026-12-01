# encoding: UTF-8

module Yandex
  # Every path names the token's owner and the site by Yandex's own ids, so
  # both are looked up once and callers give only what follows them.
  class ApiClient
    BASE_URL = "https://api.webmaster.yandex.net/v4/"
    NEWER_PREFIX = "/v4.1/"
    READ_TIMEOUT = 30
    NOT_CONNECTED = "Yandex isn't connected in this environment: run bin/rails yandex:connect"
    # A newly added site answers these until Yandex has gathered its data.
    NOT_READY = %w[HOST_NOT_LOADED HOST_NOT_INDEXED].freeze

    class Error < ApiError; end

    # A new site's refusals pass by themselves, so they needn't be reported
    # as faults.
    class NotReady < Error; end

    class << self
      # The day as Yandex wrote it, in Moscow time, rather than moved to
      # another zone where midnight there is the day before.
      def parse_date(value)
        Date.iso8601(value.to_s.first(10))
      rescue Date::Error
        nil
      end

      # Yandex writes a comma before the milliseconds, which iso8601 refuses.
      def parse_time(value)
        Time.parse(value) if value.present?
      rescue ArgumentError
        nil
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:site, :oauth, :connection)
      @site = options.fetch(:site) { Blog.url }
      @oauth = options.fetch(:oauth) { OauthClient.new }
      @connection = options[:connection]
    end

    # So a missing setup step is named rather than read as a refusal by Yandex.
    def setup_problem
      return OauthClient::NOT_CONFIGURED unless @oauth.configured?
      return "No blog address configured (credentials blog.url)" if @site.blank?

      NOT_CONNECTED unless OauthToken.current
    end

    def get(path, params = {})
      request do |headers|
        connection.get("#{host_path}/#{path}", params, headers) do |call|
          repeat_params(call)
        end
      end
    end

    def post(path, body)
      request do |headers|
        connection.post("#{host_path}/#{path}", body.to_json, headers.merge("Content-Type" => "application/json; charset=UTF-8"))
      end
    end

    # An export's file, whose address is signed, so it takes no token.
    def download(url)
      connection.get(url, nil, {"Accept" => "*/*"}).body
    rescue Faraday::Error => e
      raise error_from(e)
    end

    # Only the API's newer version takes requests to re-crawl a sitemap.
    def newer
      dup.tap { |client| client.instance_variable_set(:@prefix, NEWER_PREFIX) }
    end

    # The site as Yandex lists it. Added under several addresses, the
    # verified https one is it, since only a verified one gives any data.
    def host
      @host ||= begin
        wanted = URI(@site).host
        found = Array(request do |headers|
          connection.get("user/#{user_id}/hosts", {}, headers)
        end["hosts"])
          .select { |host| host_name(host["ascii_host_url"]) == wanted }
          .min_by do |host|
            [host["verified"] ? 0 : 1, host["ascii_host_url"].start_with?("https:") ? 0 : 1]
          end
        raise Error, "#{wanted} isn't in this Yandex account's Webmaster" unless found
        raise Error, "#{wanted} isn't verified in Yandex Webmaster" unless found["verified"]

        found
      end
    end

    # The list of sites, which host comes from, leaves this out.
    def data_status
      request { |headers| connection.get(host_path, {}, headers) }["host_data_status"]
    end

    private

    def host_path
      "#{@prefix}user/#{user_id}/hosts/#{host["host_id"]}"
    end

    def user_id
      @user_id ||= request { |headers| connection.get("user", {}, headers) }.fetch("user_id")
    end

    def host_name(url)
      URI.parse(url.to_s).host
    rescue URI::InvalidURIError
      nil
    end

    # An indicator asked for several times is sent as the same name repeated,
    # where Faraday would add "[]".
    def repeat_params(call)
      call.options.params_encoder = Faraday::FlatParamsEncoder
    end

    def request
      headers = {"Authorization" => "OAuth #{access_token}"}
      JSON.parse(yield(headers).body)
    rescue Faraday::Error => e
      raise error_from(e)
    rescue JSON::ParserError => e
      raise Error, e.message
    end

    def access_token
      @access_token ||= begin
        token = OauthToken.current or raise Error, NOT_CONNECTED
        token = renew(token) if token.refresh_due?
        raise Error, "Yandex's token has expired: run bin/rails yandex:connect" if token.expired?

        token.access_token
      end
    end

    # A refusal is only logged while the token still works, so a sync isn't
    # lost to it; the next run tries again. Locked, as a refresh token used
    # by two runs at once could leave the older answer stored.
    def renew(token)
      return token if token.refresh_token.blank?

      SyncLock.hold("yandex/oauth_token", ttl: 5.minutes) do
        token = OauthToken.store(@oauth.refresh(token.refresh_token))
      end
      token
    rescue Error => e
      Rails.logger.warn("Couldn't renew Yandex's token: #{e.message}")
      token
    end

    def error_from(error)
      status = error.response_status
      details = JSON.parse(error.response_body.to_s)
      code = details["error_code"] || details["code"]
      if NOT_READY.include?(code)
        return NotReady.new(
          "Yandex hasn't gathered the site's data yet, which takes a while after it's added (#{code})",
          status: status
        )
      end

      message = [code, details["error_message"] || details["message"]].compact_blank.join(": ")
      Error.new(
        message.present? ? "#{message} (HTTP #{status})" : error.message,
        status: status
      )
    rescue JSON::ParserError
      Error.new(error.message, status: status)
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
        faraday.use ExternalCallRecorder, service: "Yandex Webmaster"
        # Inside the recorder, so a call that got through isn't counted as failed.
        faraday.use ConnectRetry
        faraday.response :raise_error
      end
    end
  end
end
