# encoding: UTF-8

module Brave
  # https://api-dashboard.search.brave.com/api-reference/web/search/get
  class ApiClient
    URL = "https://api.search.brave.com/res/v1/web/search"
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15
    MAX_RESULTS = 20
    NOT_CONFIGURED = "Brave Search API key not configured (credentials brave.api_key)"
    TOO_FAST = "RATE_LIMITED"
    # Longer than the one-second window Brave counts calls over.
    TOO_FAST_WAIT = 1.1
    # In words that say what to do, as Brave's own don't say where.
    PROBLEMS = {
      "CREDIT_EXHAUSTED" => "Brave's prepaid credit is used up: top it up, or wait for next month's free credit",
      "USAGE_LIMIT_EXCEEDED" => "The usage limit set in Brave's dashboard is reached",
      "QUOTA_LIMITED" => "The Brave plan's monthly quota is used up",
      "SUBSCRIPTION_TOKEN_INVALID" => "Brave refused the API key (credentials brave.api_key)",
      "SUBSCRIPTION_NOT_FOUND" => "Brave found no plan for the API key: subscribe to Search in its dashboard"
    }.freeze

    class Error < StandardError
      attr_reader :code

      def initialize(message, code: nil)
        super(message)
        @code = code
      end

      # Every search after it would be refused the same way.
      def final?
        PROBLEMS.key?(code)
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:api_key, :connection)
      @api_key = options.fetch(:api_key) { Rails.application.credentials.dig(:brave, :api_key) }
      @connection = options[:connection]
    end

    def setup_problem
      return NOT_CONFIGURED if @api_key.blank?

      "No blog address configured (credentials blog.url)" if Blog.url.blank?
    end

    # Addresses only, so nothing else of the results can end up stored.
    def search(query, count: MAX_RESULTS)
      response = with_retry { connection.get(URL, params(query, count), "X-Subscription-Token" => @api_key) }
      Quota.count_search(response.headers)
      Array(JSON.parse(response.body).dig("web", "results")).filter_map { |result| result["url"] }
    rescue JSON::ParserError
      raise Error, "Brave's answer couldn't be read"
    end

    private

    # Spelling left alone, as a corrected slug would look for another page, and
    # every country and rating let in, as each could hide one that's there.
    def params(query, count)
      {q: query, count: count, country: "ALL", result_filter: "web", spellcheck: false, safesearch: "off", text_decorations: false}
    end

    def with_retry
      retried = false
      begin
        yield
      rescue Faraday::Error => e
        error = error_from(e)
        raise error if retried || error.code != TOO_FAST

        retried = true
        sleep TOO_FAST_WAIT
        retry
      end
    end

    def error_from(error)
      code, detail = begin
        JSON.parse(error.response_body.to_s)["error"]&.values_at("code", "detail")
      rescue JSON::ParserError
        nil
      end
      message = PROBLEMS[code] || [detail || error.message, ("(HTTP #{error.response_status})" if detail)].compact.join(" ")
      Error.new(message, code: code)
    end

    # Brave answers from its cache by default, which could miss a page it has
    # just added.
    def connection
      @connection ||= Faraday.new(
        headers: {"Accept" => "application/json", "Cache-Control" => "no-cache"},
        request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
      ) do |faraday|
        faraday.use ExternalCallRecorder, service: "Brave Search"
        faraday.response :raise_error
      end
    end
  end
end
