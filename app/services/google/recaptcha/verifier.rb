# encoding: UTF-8

module Google
  module Recaptcha
    # So scripted password guessing is turned away before it reaches the
    # admin login. Through reCAPTCHA Enterprise once its project is
    # configured, because only that says why a token scored low and accepts
    # feedback; through the legacy siteverify endpoint until then. Off until a
    # site key and one way of checking are set, so a local setup without them
    # still allows signing in.
    class Verifier
      VERIFY_URL = "https://www.google.com/recaptcha/api/siteverify"
      ASSESSMENTS_URL = "https://recaptchaenterprise.googleapis.com/v1/projects/%{project}/assessments"
      SCOPE = "https://www.googleapis.com/auth/cloud-platform"
      DEFAULT_MIN_SCORE = 0.5
      # Short, since the login form waits on the answer.
      OPEN_TIMEOUT = 2
      READ_TIMEOUT = 5

      # Not stored: Google keeps the scores, and the only thing wanted later is
      # the name, to send the password's outcome back as feedback.
      Assessment = Data.define(:name, :score, :reasons, :valid_token, :invalid_reason, :action) do
        def initialize(name: nil, score: nil, reasons: [], valid_token: false, invalid_reason: nil, action: nil)
          super
        end
      end

      Verdict = Struct.new(:human, :assessment) do
        def human?
          human
        end

        # Blank through the legacy siteverify endpoint, which keeps no name to
        # send feedback against.
        def assessment_name
          assessment&.name.presence
        end
      end

      class << self
        def enabled?
          new.enabled?
        end

        def site_key
          new.site_key
        end

        def check(...)
          new.check(...)
        end
      end

      attr_reader :site_key

      def initialize(options = {})
        @site_key = options.fetch(:site_key) { config[:site_key] }
        @secret_key = options.fetch(:secret_key) { config[:secret_key] }
        @min_score = (options.fetch(:min_score) { config[:min_score] }.presence || DEFAULT_MIN_SCORE).to_f
        @project = options.fetch(:project) do
          Rails.application.credentials.dig(:google, :recaptcha_project_id)
        end
        @connection = options[:connection]
        @client = options[:client] || ApiClient.new(
          scope: SCOPE,
          open_timeout: OPEN_TIMEOUT,
          read_timeout: READ_TIMEOUT,
          retry_connect: false
        )
      end

      def enabled?
        @site_key.present? && (enterprise? || @secret_key.present?)
      end

      def enterprise?
        @project.present? && @client.configured?
      end

      # A token from another form (`action`) is refused, so one scored on a
      # gentler page can't be replayed here.
      def check(token, action:, remote_ip: nil, user_agent: nil)
        return Verdict.new(true, nil) unless enabled?
        return reject(nil, "no token") if token.blank?

        assessment = if enterprise?
          assess(token, action, remote_ip, user_agent)
        else
          siteverify(token, remote_ip)
        end
        reason = rejection_reason(assessment, action)
        reason ? reject(assessment, reason) : Verdict.new(true, assessment)
      rescue Faraday::Error, JSON::ParserError, ApiClient::Error => e
        # The password still has to be right and attempts are rate limited, so
        # Google being unreachable or refusing the check shouldn't block sign-in.
        Rails.logger.warn("reCAPTCHA check skipped, Google unavailable: #{e.message}")
        Verdict.new(true, nil)
      end

      private

      def rejection_reason(assessment, action)
        unless assessment.valid_token
          return "invalid token (#{assessment.invalid_reason})"
        end
        unless assessment.action == action
          return "token for #{assessment.action.inspect}, not #{action.inspect}"
        end

        "score #{assessment.score} below #{@min_score}" if assessment.score.to_f < @min_score
      end

      def assess(token, action, remote_ip, user_agent)
        response = @client.post(
          format(ASSESSMENTS_URL, project: ERB::Util.url_encode(@project)),
          {
            event: {
              token: token,
              siteKey: @site_key,
              expectedAction: action,
              userIpAddress: remote_ip,
              userAgent: user_agent
            }.compact
          }
        )
        risk = response.fetch("riskAnalysis", {})
        token_properties = response.fetch("tokenProperties", {})
        valid = token_properties["valid"] == true
        Assessment.new(
          name: response["name"],
          score: risk["score"],
          reasons: Array(risk["reasons"]),
          # Valid tokens come with "INVALID_REASON_UNSPECIFIED", which says nothing.
          valid_token: valid,
          invalid_reason: (token_properties["invalidReason"] unless valid),
          action: token_properties["action"]
        )
      end

      def siteverify(token, remote_ip)
        result = JSON.parse(
          connection.post(VERIFY_URL, URI.encode_www_form({
            secret: @secret_key,
            response: token,
            remoteip: remote_ip
          }.compact)).body
        )
        Assessment.new(
          score: result["score"],
          valid_token: (result["success"] == true),
          invalid_reason: Array(result["error-codes"]).join(", ").presence,
          action: result["action"]
        )
      end

      def reject(assessment, reason)
        Rails.logger.info("reCAPTCHA rejected: #{reason}")
        Verdict.new(false, assessment)
      end

      def connection
        @connection ||= Faraday.new(
          headers: {
            "Content-Type" => "application/x-www-form-urlencoded",
            "Accept" => "application/json"
          },
          request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
        ) do |faraday|
          faraday.use ExternalCallRecorder
          faraday.response :raise_error
        end
      end

      def config
        Rails.application.credentials.recaptcha || {}
      end
    end
  end
end
