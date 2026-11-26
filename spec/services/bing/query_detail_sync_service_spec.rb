# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::QueryDetailSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }
  let(:page) { "https://blog.example.com/svg" }
  let(:date) { "/Date(1797494400000-0800)/" }

  def sync(queries: ["svg icons"], pages: [page])
    described_class.call(site: site, client: client, queries: queries, pages: pages, pause: 0)
  end

  def stats(name, impressions: 3)
    [
      {
        "AvgClickPosition" => -1,
        "AvgImpressionPosition" => 4.5,
        "Clicks" => 0,
        "Date" => date,
        "Impressions" => impressions,
        "Query" => name
      }
    ]
  end

  it "copies each query's daily traffic and pages, and each page's queries, as Bing dates them" do
    allow(client).to receive(:get).with("GetQueryTrafficStats", siteUrl: site, query: "svg icons")
      .and_return([{"Clicks" => 1, "Date" => date, "Impressions" => 7}])
    allow(client).to receive(:get).with("GetQueryPageStats", siteUrl: site, query: "svg icons").and_return(stats(page))
    allow(client).to receive(:get).with("GetPageQueryStats", siteUrl: site, page: page).and_return(stats("svg sprite"))

    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")
    expect(Bing::QueryTrafficStat.find_by(query: "svg icons")).to have_attributes(date: Date.new(2026, 12, 17), clicks: 1, impressions: 7)
    expect(Bing::QueryPageStat.order(query: :asc).pluck(:query, :page_path, :position, :click_position))
      .to eq([["svg icons", "/svg", 4.5, nil], ["svg sprite", "/svg", 4.5, nil]])
  end

  it "updates figures Bing revised" do
    allow(client).to receive(:get).and_return([])
    allow(client).to receive(:get).with("GetQueryPageStats", siteUrl: site, query: "svg icons").and_return(stats(page, impressions: 3))
    sync(pages: [])
    allow(client).to receive(:get).with("GetQueryPageStats", siteUrl: site, query: "svg icons").and_return(stats(page, impressions: 5))

    expect(sync(pages: []).summary).to eq("0 created, 1 updated, 0 unchanged, 0 failed")
    expect(Bing::QueryPageStat.pluck(:impressions)).to eq([5])
  end

  it "asks about the site's top queries and pages by impressions" do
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
    Bing::Stat.create!(
      report: "page",
      date: Date.current,
      page: page,
      page_path: "/svg",
      impressions: 4
    )
    allow(client).to receive(:get).and_return([])

    described_class.call(site: site, client: client, pause: 0)

    expect(client).to have_received(:get).with("GetQueryTrafficStats", siteUrl: site, query: "common")
    expect(client).to have_received(:get).with("GetQueryTrafficStats", siteUrl: site, query: "rare")
    expect(client).to have_received(:get).with("GetPageQueryStats", siteUrl: site, page: page)
  end

  it "goes on past one refused query, but stops when Bing throttles" do
    allow(client).to receive(:get).and_return([])
    allow(client).to receive(:get).with("GetQueryTrafficStats", siteUrl: site, query: "a").and_raise(Bing::ApiClient::Error, "InternalError (HTTP 500)")
    allow(client).to receive(:get).with("GetQueryPageStats", siteUrl: site, query: "b").and_raise(Bing::ApiClient::Error, "ThrottleHost (HTTP 400)")

    result = sync(queries: %w[a b], pages: [page])

    expect(result.errors).to eq(["Bing traffic of \"a\": InternalError (HTTP 500)", described_class::THROTTLED])
    expect(client).not_to have_received(:get).with("GetPageQueryStats", any_args)
  end

  it "says when no key is configured" do
    result = described_class.call(site: site, client: Bing::ApiClient.new(api_key: nil), queries: [], pages: [])

    expect(result.errors).to eq([Bing::ApiClient::NOT_CONFIGURED])
  end
end
