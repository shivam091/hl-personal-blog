# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::ApiClient do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new(url: described_class::BASE_URL) do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  end
  let(:oauth) { instance_double(Yandex::OauthClient, configured?: true) }
  let(:client) { described_class.new(
    site: "https://blog.example.com",
    oauth: oauth,
    connection: connection
  ) }
  let(:hosts) do
    [
      {
        "host_id" => "http:blog.example.com:80",
        "ascii_host_url" => "http://blog.example.com/",
        "verified" => false
      },
      {
        "host_id" => "https:blog.example.com:443",
        "ascii_host_url" => "https://blog.example.com/",
        "verified" => true
      }
    ]
  end

  before do
    Yandex::OauthToken.store("access_token" => "tok", "refresh_token" => "ref", "expires_in" => 1.year.to_i)
    stubs.get("/v4/user") do |env|
      [200, {}, {user_id: 7}.to_json] if env.request_headers["Authorization"] == "OAuth tok"
    end
    stubs.get("/v4/user/7/hosts") { [200, {}, {hosts: hosts}.to_json] }
  end

  it "asks under the owner's and the verified site's ids, repeating a parameter given several values" do
    stubs.get("/v4/user/7/hosts/https:blog.example.com:443/search-queries/all/history") do |env|
      expect(env.url.query).to eq("query_indicator=TOTAL_SHOWS&query_indicator=TOTAL_CLICKS")
      [200, {}, {indicators: {}}.to_json]
    end

    expect(client.get("search-queries/all/history", query_indicator: %w[TOTAL_SHOWS TOTAL_CLICKS])).to eq("indicators" => {})
  end

  it "says when the site isn't verified" do
    hosts.each { |host| host["verified"] = false }

    expect { client.host }.to raise_error(described_class::Error, "blog.example.com isn't verified in Yandex Webmaster")
  end

  it "says when Yandex has no data for the site yet" do
    stubs.get("/v4/user/7/hosts/https:blog.example.com:443/summary") do
      [404, {}, {error_code: "HOST_NOT_LOADED"}.to_json]
    end

    expect { client.get("summary") }.to raise_error(described_class::NotReady, /hasn't gathered the site's data yet/)
  end

  it "reads the state of the site's data" do
    stubs.get("/v4/user/7/hosts/https:blog.example.com:443") do
      [200, {}, {host_data_status: "NOT_LOADED"}.to_json]
    end

    expect(client.data_status).to eq("NOT_LOADED")
  end

  it "renews a token due for it and uses the new one" do
    Yandex::OauthToken.current.update!(issued_at: 4.months.ago)
    allow(oauth).to receive(:refresh).with("ref").and_return("access_token" => "tok", "refresh_token" => "ref2", "expires_in" => 1.year.to_i)

    client.host

    expect(Yandex::OauthToken.current.refresh_token).to eq("ref2")
  end

  it "goes on with a token that still works when renewing is refused" do
    Yandex::OauthToken.current.update!(issued_at: 4.months.ago)
    allow(oauth).to receive(:refresh).and_raise(described_class::Error, "invalid_grant")

    expect(client.host["host_id"]).to eq("https:blog.example.com:443")
  end

  it "stops at an expired token it can't renew" do
    Yandex::OauthToken.current.update!(expires_at: 1.day.ago)
    allow(oauth).to receive(:refresh).and_raise(described_class::Error, "invalid_grant")

    expect { client.host }.to raise_error(described_class::Error, /expired/)
  end

  it "isn't ready without a token" do
    Yandex::OauthToken.delete_all

    expect(client.setup_problem).to eq(described_class::NOT_CONNECTED)
  end

  it "reads Yandex's days in its own zone and its comma before milliseconds" do
    expect(described_class.parse_date("2026-12-20T00:00:00.000+03:00")).to eq(Date.new(2026, 12, 20))
    expect(described_class.parse_time("2026-12-20T00:00:00,000+0300")).to eq(Time.utc(2026, 12, 19, 21))
    expect(described_class.parse_time("soon")).to be_nil
  end
end
