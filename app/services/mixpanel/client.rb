# encoding: UTF-8

module Mixpanel
  # The raw export rather than the Query API, since it returns every event
  # with all its properties, and a whole day costs one of the project's 60
  # hourly queries where reports built from queries would spend them fast.
  #
  # Setup: Mixpanel → Organization settings → Service accounts → Add, with
  # at least the Analyst role on the blog's project, then put its username
  # and secret, the project's id and its region's export host in credentials
  # mixpanel.* (see the README's Configuration).
  class Client
    EXPORT_PATH = "/api/2.0/export"
    # The US host; a project kept in EU or India residency is read from
    # data-eu.mixpanel.com or data-in.mixpanel.com instead.
    DEFAULT_HOST = "data.mixpanel.com"
    # Annotations, Lexicon and the Query API live on the app's own host in
    # the same region as the export.
    APP_HOSTS = {"data.mixpanel.com" => "mixpanel.com", "data-eu.mixpanel.com" => "eu.mixpanel.com", "data-in.mixpanel.com" => "in.mixpanel.com"}.freeze
    # Mixpanel's US hosts have taken over 5 seconds to accept a connection
    # from some networks.
    OPEN_TIMEOUT = 15
    # Mixpanel streams the day as it reads it, which for a busy day takes a while.
    READ_TIMEOUT = 120
    # Mixpanel's whole reply when the export is asked of a region the
    # project isn't kept in, sent with a 200.
    TERMINATED = "terminated early"
    # Doubling waits: a rate limit or a busy Mixpanel usually clears within
    # seconds, and four tries over half a minute ride that out without
    # holding a sync for long when it doesn't.
    RETRY_WAITS = [2, 4, 8, 16].freeze
    # Worth asking again: Mixpanel's limits and its own outages pass. A
    # refused login or a bad request would only be refused again.
    RETRY_STATUSES = [408, 429, 500, 502, 503, 504].freeze
    # Mixpanel documents no link to a single replay, so the layout its app
    # uses can be put in credentials mixpanel.replay_url if it moves.
    REPLAY_URL = "https://%{app_host}/project/%{project_id}/app/session-replay#replay_id=%{replay_id}&distinct_id=%{distinct_id}&time=%{time}"
    NOT_CONFIGURED = "Mixpanel not configured (credentials mixpanel.project_id, service_account_username, service_account_secret)"

    class Error < StandardError
      attr_reader :status

      def initialize(message, status: nil)
        super(message)
        @status = status
      end
    end

    # A day whose stream broke off partway reads as a bad last line, and
    # asking again usually gets it whole.
    class Truncated < StandardError; end

    def initialize(options = {})
      options.assert_valid_keys(:project_id, :username, :secret, :host, :replay_url, :connection, :app_connection, :sleeper)
      credentials = Rails.application.credentials.mixpanel || {}
      @project_id = options.fetch(:project_id) { credentials[:project_id] }
      @username = options.fetch(:username) { credentials[:service_account_username] }
      @secret = options.fetch(:secret) { credentials[:service_account_secret] }
      @host = options.fetch(:host) { credentials[:data_host].presence || DEFAULT_HOST }
      @replay_url = options.fetch(:replay_url) { credentials[:replay_url].presence || REPLAY_URL }
      @connection = options[:connection]
      @app_connection = options[:app_connection]
      # Injected so specs can check the waits without sitting through them.
      @sleeper = options.fetch(:sleeper) { ->(seconds) { sleep(seconds) } }
    end

    # On the region's own host, since a project kept in EU or India
    # residency doesn't open on the US one.
    def project_url
      "https://#{app_host}/project/#{@project_id}" if @project_id.present?
    end

    attr_reader :project_id

    def configured?
      [@project_id, @username, @secret].all?(&:present?)
    end

    # The project's time zone setting doesn't move these days: Mixpanel reads
    # export dates as UTC for any project made since 2023.
    def export(date)
      with_retries do
        body = connection.get(EXPORT_PATH, project_id: @project_id, from_date: date.iso8601, to_date: date.iso8601).body.to_s
        if body.strip == TERMINATED
          raise Error, "Mixpanel cut the export short (#{TERMINATED.inspect}), which it does when data_host is another region than the project's " \
            "(credentials mixpanel.data_host: data.mixpanel.com for US, data-eu or data-in for EU or India)"
        end

        parse_lines(body)
      end
    end

    # Nil without a project id, since a link without one opens nothing.
    def replay_url(replay_id, distinct_id: nil, time: nil)
      return if @project_id.blank? || replay_id.blank?

      format(@replay_url, app_host: app_host, project_id: ERB::Util.url_encode(@project_id),
        replay_id: ERB::Util.url_encode(replay_id), distinct_id: ERB::Util.url_encode(distinct_id.to_s), time: time.to_i)
    end

    # The app API (annotations, Lexicon), under the project's own path.
    def app_get(path, params = {})
      app_request { app_connection.get("/api/app/projects/#{@project_id}/#{path}", params) }
    end

    def app_post(path, body)
      app_request { app_connection.post("/api/app/projects/#{@project_id}/#{path}", body.to_json, "Content-Type" => "application/json") }
    end

    private

    def parse_lines(body)
      lines = body.each_line.map(&:strip).reject(&:empty?)
      lines.each_with_index.map do |line, index|
        JSON.parse(line)
      rescue JSON::ParserError => e
        # Only the last line can be a stream cut off; a bad line before it is
        # Mixpanel sending something else entirely.
        raise Truncated, e.message if index == lines.size - 1

        raise Error, "Mixpanel sent an unreadable export: #{e.message}"
      end
    end

    def app_request(&block)
      with_retries { JSON.parse(block.call.body.presence || "{}") }
    rescue JSON::ParserError => e
      raise Error, "Mixpanel sent an unreadable reply: #{e.message}"
    end

    def with_retries
      attempt = 0
      begin
        yield
      rescue Faraday::Error, Truncated => e
        wait = RETRY_WAITS[attempt] if retryable?(e)
        raise translated(e) unless wait

        attempt += 1
        Rails.logger.info("Mixpanel: #{e.class.name.demodulize} (#{status_of(e) || "no response"}), trying again in #{wait}s (#{attempt} of #{RETRY_WAITS.size})")
        @sleeper.call(wait)
        retry
      end
    end

    def retryable?(error)
      return true if error.is_a?(Truncated)
      return true if error.is_a?(Faraday::ConnectionFailed) || error.is_a?(Faraday::TimeoutError)

      RETRY_STATUSES.include?(status_of(error))
    end

    def status_of(error)
      error.response_status if error.respond_to?(:response_status)
    end

    def translated(error)
      return Error.new("Mixpanel's export kept breaking off: #{error.message}") if error.is_a?(Truncated)

      Error.new(error_message(error), status: status_of(error))
    end

    # Mixpanel explains a refusal in the body ("Invalid credentials",
    # "rate limit exceeded"); the status line alone says only "400".
    def error_message(error)
      body = error.response_body.to_s if error.respond_to?(:response_body)
      details = JSON.parse(body.to_s)
      (details["error"] if details.is_a?(Hash)).presence || error.message
    rescue JSON::ParserError
      body.presence&.truncate(200) || error.message
    end

    def app_host
      APP_HOSTS.fetch(@host, "mixpanel.com")
    end

    def connection
      @connection ||= build_connection(@host)
    end

    def app_connection
      @app_connection ||= build_connection(app_host)
    end

    def build_connection(host)
      Faraday.new(
        url: "https://#{host}",
        headers: {"Accept" => "application/json", "User-Agent" => "harshal-ladhe-backend mixpanel sync"},
        request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
      ) do |faraday|
        faraday.request :authorization, :basic, @username, @secret
        faraday.use ExternalCallRecorder, service: "Mixpanel"
        faraday.response :raise_error
      end
    end
  end
end
