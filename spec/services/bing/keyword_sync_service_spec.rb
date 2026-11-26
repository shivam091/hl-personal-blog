# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::KeywordSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }

  def sync(keywords: ["svg icons"])
    described_class.call(client: client, keywords: keywords, pause: 0)
  end

  def weeks(*figures)
    figures.map.with_index do |(exact, broad), index|
      {
        "BroadImpressions" => broad,
        "Date" => "/Date(#{(Time.utc(2026, 11, 30) + index.weeks).to_i * 1000})/",
        "Impressions" => exact,
        "Query" => "SVG Icons"
      }
    end
  end

  it "copies each week Bing gives for the keyword, in the market asked about" do
    allow(client).to receive(:get).with("GetKeywordStats", q: "svg icons", country: "in", language: "en-IN")
      .and_return(weeks([120, 900], [80, 700]))

    expect(sync.summary).to eq("2 created, 0 updated, 0 unchanged, 0 failed")
    expect(Bing::KeywordStat.order(date: :asc).pluck(:query, :date, :impressions, :broad_impressions))
      .to eq([["svg icons", Date.new(2026, 11, 30), 120, 900], ["svg icons", Date.new(2026, 12, 7), 80, 700]])
    expect(Bing::KeywordStat.latest_weeks.first).to have_attributes(query: "svg icons", impressions: 80, average: 100.0, weeks: 2)
  end

  it "picks the site's top Bing queries by impressions" do
    Bing::Stat.create!(
      report: "query",
      date: Date.current,
      query: "rare",
      impressions: 1
    )
    Bing::Stat.create!(
      report: "query",
      date: Date.current,
      query: "common",
      impressions: 9
    )
    allow(client).to receive(:get).and_return([])

    described_class.call(client: client, pause: 0)

    expect(client).to have_received(:get).with("GetKeywordStats", q: "common", country: "in", language: "en-IN").ordered
    expect(client).to have_received(:get).with("GetKeywordStats", q: "rare", country: "in", language: "en-IN").ordered
  end

  it "stops when Bing throttles" do
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "ThrottleHost (HTTP 400)")

    expect(sync(keywords: %w[a b]).errors).to eq([described_class::THROTTLED])
    expect(client).to have_received(:get).once
  end

  it "says when no key is configured" do
    expect(described_class.call(client: Bing::ApiClient.new(api_key: nil), keywords: []).errors).to eq([Bing::ApiClient::NOT_CONFIGURED])
  end
end
