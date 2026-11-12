# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::Recaptcha::AnnotationService do
  let(:url) {
    "https://recaptchaenterprise.googleapis.com/v1/projects/123/assessments/abc:annotate"
  }
  let(:name) { "projects/123/assessments/abc" }

  it "sends the password outcome" do
    sent = nil
    google_stubs.post(url) do |env|
      sent = JSON.parse(env.body); [200, {}, "{}"]
    end

    expect(described_class.call(name, "INCORRECT_PASSWORD", client: google_client)).to be_nil
    expect(sent).to eq("reasons" => ["INCORRECT_PASSWORD"])
  end

  it "returns Google's error instead of raising" do
    google_stubs.post(url) do
      [403, {}, {error: {message: "Permission denied"}}.to_json]
    end

    expect(described_class.call(name, "INCORRECT_PASSWORD", client: google_client)).to eq("projects/123/assessments/abc: Permission denied")
  end

  it "skips a check that has nothing to annotate, or an outcome Google wouldn't take" do
    expect(described_class.call(nil, "CORRECT_PASSWORD", client: google_client)).to include("no Enterprise assessment")
    expect(described_class.call(name, "MAYBE", client: google_client)).to include("isn't a password outcome")
  end
end
