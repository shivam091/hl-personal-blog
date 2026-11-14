# encoding: UTF-8

module Google
  module Recaptcha
    class AnnotateAssessmentJob < ApplicationJob
      queue_as :default

      def perform(name, password_outcome)
        error = AnnotationService.call(name, password_outcome)
        Rails.logger.warn("reCAPTCHA annotation: #{error}") if error
      end
    end
  end
end
