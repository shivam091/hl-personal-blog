# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::PerformanceSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }
  # In Bing's own form, offset and all, so a day near midnight is checked
  # to land on the date Bing meant.
  let(:day) { "/Date(1796112000000-0800)/" }

  def answer(method, rows)
    allow(client).to receive(:get).with(method, siteUrl: site).and_return(rows)
  end

  def sync
    described_class.call(site: site, client: client)
  end

  before do
    answer("GetRankAndTrafficStats", [
      {"Date" => day, "Clicks" => 7, "Impressions" => 120}
    ])
    answer("GetPageStats", [
      {
        "Date" => day,
        "Query" => "https://blog.example.com/posts/grid",
        "Clicks" => 3,
        "Impressions" => 40,
        "AvgImpressionPosition" => 6.5,
        "AvgClickPosition" => 4
      }
    ])
    answer("GetQueryStats", [
      {
        "Date" => day,
        "Query" => "css grid",
        "Clicks" => 0,
        "Impressions" => 30,
        "AvgImpressionPosition" => 9,
        "AvgClickPosition" => -1
      }
    ])
  end

  it "stores the site's totals, pages and queries apart, on Bing's own day" do
    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")

    expect(Bing::Stat.site_totals.sole).to have_attributes(date: Date.new(2026, 12, 1), clicks: 7, impressions: 120, position: nil)
    expect(Bing::Stat.pages.sole).to have_attributes(
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      query: nil,
      position: 6.5,
      click_position: 4.0
    )
    expect(Bing::Stat.queries.sole).to have_attributes(query: "css grid", page: nil, position: 9.0, click_position: nil)
  end

  it "updates figures Bing revised and leaves the rest" do
    sync
    answer("GetRankAndTrafficStats", [
      {"Date" => day, "Clicks" => 9, "Impressions" => 120}
    ])

    expect(sync.summary).to eq("0 created, 1 updated, 2 unchanged, 0 failed")
    expect(Bing::Stat.site_totals.sole.clicks).to eq(9)
  end

  it "keeps the reports Bing answered when one is refused, naming a shared cause once" do
    allow(client).to receive(:get).with("GetQueryStats", siteUrl: site).and_raise(Bing::ApiClient::Error, "NotAuthorized (HTTP 400)")
    allow(client).to receive(:get).with("GetPageStats", siteUrl: site).and_raise(Bing::ApiClient::Error, "NotAuthorized (HTTP 400)")

    result = sync

    expect(result.errors).to eq(["Bing page stats: NotAuthorized (HTTP 400)"])
    expect(Bing::Stat.site_totals.count).to eq(1)
  end

  it "averages position only over rows that have one" do
    sync
    grouped = Bing::Stat.grouped(Bing::Stat.all, by: []).totals

    expect(grouped.position).to eq((6.5 * 40 + 9 * 30) / 70.0)
    expect(grouped.clicks).to eq(10)
  end
end
