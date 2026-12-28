# encoding: UTF-8

require "rails_helper"

RSpec.describe Brave::ApiClient do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new do |faraday|
      faraday.response :raise_error
      faraday.adapter :test, stubs
    end
  end
  let(:client) { described_class.new(api_key: "secret", connection: connection) }
  let(:path) { "/res/v1/web/search" }

  before { allow(client).to receive(:sleep) }

  def refusal(status, code)
    [status, {}, {type: "ErrorResponse", error: {code: code, status: status, detail: "Nope"}}.to_json]
  end

  it "gives the addresses found, sends the key as a header and counts the search" do
    stubs.get(path) do |env|
      expect(env.request_headers["X-Subscription-Token"]).to eq("secret")
      expect(env.params).to include("q" => "site:a.b css", "count" => "20", "result_filter" => "web")
      [200, {"X-RateLimit-Limit" => "50, 0", "X-RateLimit-Remaining" => "49, 0"}, {web: {results: [{url: "https://a.b/css", title: "CSS"}]}}.to_json]
    end

    expect(client.search("site:a.b css")).to eq(["https://a.b/css"])
    expect(Brave::Quota.current.searches).to eq(1)
  end

  it "gives nothing when Brave has no web results" do
    stubs.get(path) { [200, {}, "{}"] }

    expect(client.search("x")).to eq([])
  end

  it "waits and tries once more when it was too fast" do
    answers = [refusal(429, "RATE_LIMITED"), [200, {}, "{}"]]
    stubs.get(path) { answers.shift }

    expect(client.search("x")).to eq([])
    expect(client).to have_received(:sleep).once
  end

  it "says what to do about a refusal, and doesn't count it" do
    stubs.get(path) { refusal(402, "CREDIT_EXHAUSTED") }

    expect { client.search("x") }.to raise_error(described_class::Error, /credit is used up/) { |error| expect(error).to be_final }
    expect(Brave::Quota.current.searches).to eq(0)
  end

  it "passes on any other failure as one that may pass" do
    stubs.get(path) { refusal(500, "INTERNAL") }

    expect { client.search("x") }.to raise_error(described_class::Error, "Nope (HTTP 500)") { |error| expect(error).not_to be_final }
  end

  it "needs a key" do
    expect(described_class.new(api_key: nil).setup_problem).to eq(described_class::NOT_CONFIGURED)
  end
end
