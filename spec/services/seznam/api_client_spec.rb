# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::ApiClient do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new(url: described_class::BASE_URL) do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  end
  let(:waits) { [] }
  let(:client) { described_class.new(
    api_key: "k3y",
    connection: connection,
    clock: -> { 0 },
    sleeper: ->(seconds) { waits << seconds }
  ) }

  it "sends the key with each call, spaced out to stay within Seznam's limit" do
    stubs.get("/wm-api/web/document") do |env|
      expect(env.params).to eq("key" => "k3y", "url" => "https://blog.example.com/a")
      [200, {}, {isIndexed: true}.to_json]
    end

    2.times do
      expect(client.get("web/document", url: "https://blog.example.com/a")).to eq("isIndexed" => true)
    end
    expect(waits).to eq([described_class::PACE])
  end

  it "answers nil while Seznam has no data" do
    stubs.get("/wm-api/web") { [204, {}, ""] }

    expect(client.get("web")).to be_nil
  end

  it "tries a read again when Seznam is down, but not a refusal" do
    answers = [[503, {}, ""], [200, {}, "{}"]]
    stubs.get("/wm-api/web") { answers.shift }
    expect(client.get("web")).to eq({})

    calls = 0
    stubs.get("/wm-api/web/documents") do
      calls += 1; [401, {}, {title: "Unauthorized", detail: "Bad key"}.to_json]
    end
    expect { client.get("web/documents") }.to raise_error(described_class::Error, "Unauthorized: Bad key (HTTP 401)")
    expect(calls).to eq(1)
  end

  it "posts only once, as a failed one may have counted" do
    calls = 0
    stubs.post("/wm-api/web/document/reindex") do |env|
      calls += 1
      expect(env.params).to eq("key" => "k3y", "url" => "https://blog.example.com/a")
      [503, {}, ""]
    end

    expect {
      client.post("web/document/reindex", url: "https://blog.example.com/a")
    }.to raise_error(described_class::Error) { |error|
      expect(error.status).to eq(503)
      expect(error.message).not_to include("k3y")
    }
    expect(calls).to eq(1)
  end

  it "isn't ready without a key" do
    expect(described_class.new(api_key: nil).setup_problem).to eq(described_class::NOT_CONFIGURED)
    expect(client.setup_problem).to be_nil
  end

  it "reads times in seconds or milliseconds, and none from zero" do
    time = Time.utc(2026, 12, 20)
    expect(described_class.parse_time(time.to_i)).to eq(time)
    expect(described_class.parse_time(time.to_i * 1000)).to eq(time)
    expect(described_class.parse_time(0)).to be_nil
    expect(described_class.parse_time(nil)).to be_nil
  end
end
