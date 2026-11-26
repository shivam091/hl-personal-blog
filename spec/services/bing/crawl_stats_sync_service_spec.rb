# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::CrawlStatsSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }

  def sync
    described_class.call(site: site, client: client)
  end

  def day(date, crawled: 0, **figures)
    {
      "Date" => "/Date(#{Time.utc(*date).to_i * 1000})/",
      "CrawledPages" => crawled,
      "CrawlErrors" => 0,
      "InIndex" => 0,
      "InLinks" => 0,
      "Code2xx" => 0,
      "Code301" => 0,
      "Code302" => 0,
      "Code4xx" => 0,
      "Code5xx" => 0,
      "AllOtherCodes" => 0,
      "BlockedByRobotsTxt" => 0,
      "DnsFailures" => 0,
      "ConnectionTimeout" => 0,
      "ContainsMalware" => 0,
      **figures
    }
  end

  it "copies each day Bing gives, in the blog's own names" do
    allow(client).to receive(:get).with("GetCrawlStats", siteUrl: site)
      .and_return([day([2026, 12, 20], crawled: 56, "InIndex" => 3, "Code2xx" => 4, "CrawlErrors" => 1, "ConnectionTimeout" => 1)])

    expect(sync.summary).to eq("1 created, 0 updated, 0 unchanged, 0 failed")
    expect(Bing::CrawlStat.find_by(date: Date.new(2026, 12, 20)))
      .to have_attributes(crawled_pages: 56, in_index: 3, code_2xx: 4, crawl_errors: 1, connection_timeouts: 1)
  end

  it "keeps the days Bing no longer gives" do
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 1), crawled_pages: 9)
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 20), crawled_pages: 1)
    allow(client).to receive(:get).and_return([day([2026, 12, 20], crawled: 5), day([2026, 12, 21], crawled: 2)])

    expect(sync.summary).to eq("1 created, 1 updated, 0 unchanged, 0 failed")
    expect(Bing::CrawlStat.order(date: :asc).pluck(:date, :crawled_pages)).to eq([[Date.new(2026, 12, 1), 9], [Date.new(2026, 12, 20), 5], [Date.new(2026, 12, 21), 2]])
  end

  it "keeps what it has when Bing gives no days at all" do
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 20), crawled_pages: 1)
    allow(client).to receive(:get).and_return([])

    expect(sync.errors).to eq(["Bing crawl stats: Bing returned no days"])
    expect(Bing::CrawlStat.count).to eq(1)
  end

  it "reports Bing's refusal" do
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "InvalidApiKey (HTTP 400)")

    expect(sync.errors).to eq(["Bing crawl stats: InvalidApiKey (HTTP 400)"])
  end

  it "says when no key is configured" do
    result = described_class.call(site: site, client: Bing::ApiClient.new(api_key: nil))

    expect(result.errors).to eq([Bing::ApiClient::NOT_CONFIGURED])
  end
end
