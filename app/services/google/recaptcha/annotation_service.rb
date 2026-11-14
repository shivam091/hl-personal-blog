# encoding: UTF-8

module Google
  module Recaptcha
    # Exists so Google can tune this site's scores on whether the password
    # that followed an assessment was right.
    class AnnotationService
      # Limited to what Google accepts as feedback, so a bad value is caught
      # here rather than refused by Google later.
      PASSWORD_OUTCOMES = %w[CORRECT_PASSWORD INCORRECT_PASSWORD].freeze
      ANNOTATE_URL = "https://recaptchaenterprise.googleapis.com/v1/%{name}:annotate"

      class << self
        def call(...)
          new(...).call
        end
      end

      def initialize(name, password_outcome, client: ApiClient.new(scope: Verifier::SCOPE))
        @name = name
        @password_outcome = password_outcome
        @client = client
      end

      def call
        return "no Enterprise assessment to annotate" if @name.blank?
        return "#{@name}: #{@password_outcome.inspect} isn't a password outcome" unless PASSWORD_OUTCOMES.include?(@password_outcome)
        return ApiClient::NOT_CONFIGURED unless @client.configured?

        # The name is a path ("projects/p/assessments/a"), so it isn't escaped.
        @client.post(format(ANNOTATE_URL, name: @name), {reasons: [@password_outcome]})
        nil
      rescue ApiClient::Error => e
        "#{@name}: #{e.message}"
      end
    end
  end
end
