# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::Recaptcha::Verifier do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) {
    Faraday.new do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  }
  let(:assessments_url) {
    "https://recaptchaenterprise.googleapis.com/v1/projects/blog-project/assessments"
  }
  let(:sent) { [] }

  describe "through siteverify, while no Enterprise project is configured" do
    def verifier(**options)
      described_class.new(
        site_key: "site",
        secret_key: "secret",
        project: nil,
        connection: connection,
        client: google_client,
        **options
      )
    end

    def stub_verdict(**verdict)
      stubs.post(described_class::VERIFY_URL) do |env|
        sent << URI.decode_www_form(env.body).to_h
        [200, {},
          {
            success: true,
            action: "login",
            score: 0.9,
            hostname: "admin.example.com",
            challenge_ts: "2026-10-11T10:00:00Z"
          }.merge(verdict).to_json
        ]
      end
    end

    it "passes a confident token for the expected action, sending the secret and client IP, with nothing to annotate" do
      stub_verdict

      verdict = verifier.check("token", action: "login", remote_ip: "203.0.113.5", user_agent: "Firefox")
      expect(verdict).to be_human
      expect(sent.sole).to eq("secret" => "secret", "response" => "token", "remoteip" => "203.0.113.5")
      expect(verdict.assessment).to have_attributes(name: nil, action: "login", score: 0.9, valid_token: true)
      expect(verdict.assessment_name).to be_nil
    end

    it "rejects a low score, using the configured threshold" do
      stub_verdict(score: 0.6)

      expect(verifier.check("token", action: "login")).to be_human
      expect(verifier(min_score: 0.7).check("token", action: "login")).not_to be_human
    end

    it "rejects an invalid token or one for another action" do
      stub_verdict(success: false, "error-codes": ["timeout-or-duplicate"])
      verdict = verifier.check("token", action: "login")
      expect(verdict).not_to be_human
      expect(verdict.assessment).to have_attributes(valid_token: false, invalid_reason: "timeout-or-duplicate")

      stubs = Faraday::Adapter::Test::Stubs.new do |s|
        s.post(described_class::VERIFY_URL) do
          [200, {}, {success: true, action: "contact", score: 0.9}.to_json]
        end
      end
      other = described_class.new(
        site_key: "site",
        secret_key: "secret",
        project: nil,
        connection: Faraday.new { |f| f.adapter :test, stubs }
      )
      expect(other.check("token", action: "login")).not_to be_human
    end

    it "rejects a missing token without asking Google" do
      verdict = verifier.check("", action: "login")

      expect(verdict).not_to be_human
      expect(verdict.assessment).to be_nil
    end

    it "lets the request through when Google can't be reached" do
      stubs.post(described_class::VERIFY_URL) do
        raise Faraday::ConnectionFailed, "down"
      end

      expect(verifier.check("token", action: "login")).to be_human
    end
  end

  describe "through reCAPTCHA Enterprise" do
    def verifier(**options)
      described_class.new(
        site_key: "site",
        secret_key: nil,
        project: "blog-project",
        client: google_client,
        **options
      )
    end

    def stub_assessment(risk: {}, token: {})
      google_stubs.post(assessments_url) do |env|
        sent << JSON.parse(env.body)
        [200, {}, {
          name: "projects/123/assessments/abc",
          riskAnalysis: {score: 0.9, reasons: []}.merge(risk),
          tokenProperties: {
            valid: true,
            invalidReason: "INVALID_REASON_UNSPECIFIED",
            action: "login",
            hostname: "admin.example.com",
            createTime: "2026-10-11T10:00:00Z"
          }.merge(token)
        }.to_json]
      end
    end

    it "is enabled without a secret key, and gives Google's assessment name to send feedback against" do
      stub_assessment

      expect(verifier).to be_enabled
      verdict = verifier.check("token", action: "login", remote_ip: "203.0.113.5", user_agent: "Firefox")
      expect(verdict).to be_human
      expect(sent.sole).to eq("event" => {
        "token" => "token",
        "siteKey" => "site",
        "expectedAction" => "login",
        "userIpAddress" => "203.0.113.5",
        "userAgent" => "Firefox"
      })
      expect(verdict.assessment_name).to eq("projects/123/assessments/abc")
      expect(verdict.assessment).to have_attributes(score: 0.9, reasons: [], valid_token: true, invalid_reason: nil, action: "login")
    end

    it "rejects a low score, still naming the assessment so a wrong password can be reported" do
      stub_assessment(risk: {
        score: 0.1,
        reasons: %w[AUTOMATION TOO_MUCH_TRAFFIC]
      })

      verdict = verifier.check("token", action: "login")
      expect(verdict).not_to be_human
      expect(verdict.assessment).to have_attributes(score: 0.1, reasons: %w[AUTOMATION TOO_MUCH_TRAFFIC])
    end

    it "rejects an invalid token, keeping Google's reason" do
      stub_assessment(risk: {score: 0.0}, token: {
        valid: false,
        invalidReason: "EXPIRED",
        action: ""
      })

      verdict = verifier.check("token", action: "login")
      expect(verdict).not_to be_human
      expect(verdict.assessment).to have_attributes(valid_token: false, invalid_reason: "EXPIRED")
    end

    it "lets the request through when Google refuses the check" do
      google_stubs.post(assessments_url) do
        [403, {}, {error: {message: "Permission 'recaptchaenterprise.assessments.create' denied"}}.to_json]
      end

      verdict = verifier.check("token", action: "login")
      expect(verdict).to be_human
      expect(verdict.assessment_name).to be_nil
    end
  end

  it "passes everything while the keys aren't set" do
    verifier = described_class.new(
      site_key: "",
      secret_key: nil,
      project: "blog-project",
      client: google_client
    )

    expect(verifier).not_to be_enabled
    expect(verifier.check(nil, action: "login")).to be_human
  end
end
