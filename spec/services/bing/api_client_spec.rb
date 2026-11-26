# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::ApiClient do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new(url: described_class::BASE_URL) do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  end
  let(:client) { described_class.new(
    api_key: "secret",
    connection: connection
  ) }

  it "passes the key as a parameter and unwraps Bing's d" do
    stubs.get("/webmaster/api.svc/json/GetFeeds") do |env|
      expect(env.params).to include("apikey" => "secret", "siteUrl" => "https://blog.example.com/")
      [200, {}, {d: [{"Url" => "https://blog.example.com/sitemap.xml"}]}.to_json]
    end

    expect(client.get("GetFeeds", siteUrl: "https://blog.example.com/")).to eq([{"Url" => "https://blog.example.com/sitemap.xml"}])
  end

  it "posts JSON with the key in the query" do
    stubs.post("/webmaster/api.svc/json/SubmitFeed?apikey=secret") do |env|
      expect(JSON.parse(env.body)).to eq("siteUrl" => "https://blog.example.com/", "feedUrl" => "https://blog.example.com/sitemap.xml")
      [200, {}, {d: nil}.to_json]
    end

    expect(client.post("SubmitFeed", siteUrl: "https://blog.example.com/", feedUrl: "https://blog.example.com/sitemap.xml")).to be_nil
  end

  it "says why Bing refused" do
    stubs.get("/webmaster/api.svc/json/GetFeeds") do
      [400, {}, {ErrorCode: 3, Message: "InvalidApiKey"}.to_json]
    end

    expect { client.get("GetFeeds", siteUrl: "x") }.to raise_error(described_class::Error, "InvalidApiKey (HTTP 400)")
  end

  it "is unconfigured without a key" do
    expect(described_class.new(api_key: "")).not_to be_configured
  end

  describe ".parse_date" do
    it "reads the day in the offset Bing gives" do
      expect(described_class.parse_date("/Date(1316156400000-0700)/")).to eq(Date.new(2011, 9, 16))
    end

    it "treats Bing's no-date and junk as none" do
      expect(described_class.parse_date("/Date(-62135568000000)/")).to be_nil
      expect(described_class.parse_date("soon")).to be_nil
    end
  end
end
