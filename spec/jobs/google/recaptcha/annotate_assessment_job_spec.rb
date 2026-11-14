# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::Recaptcha::AnnotateAssessmentJob do
  it "sends the password outcome against the assessment's name" do
    allow(Google::Recaptcha::AnnotationService).to receive(:call) { nil }

    described_class.perform_now("projects/123/assessments/abc", "CORRECT_PASSWORD")

    expect(Google::Recaptcha::AnnotationService).to have_received(:call).with("projects/123/assessments/abc", "CORRECT_PASSWORD")
  end
end
