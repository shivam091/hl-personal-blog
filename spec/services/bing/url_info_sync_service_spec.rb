# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::UrlInfoSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }

  def page(path, **fields)
    CrawledPage.create!(url: "https://blog.example.com#{path}", last_modified_at: Time.utc(2026, 12, 1), **fields)
  end

  def answer(url, info)
    allow(client).to receive(:get).with("GetUrlInfo", siteUrl: site, url: url).and_return(info)
  end

  def sync(**options)
    described_class.call(site: site, client: client, pause: 0, **options)
  end

  it "keeps what Bing knows of each page, reading 0 and its no-date as unknown" do
    crawled = page("/crawled")
    unseen = page("/unseen")
    answer(crawled.url, {"HttpStatus" => 200, "LastCrawledDate" => "/Date(1796112000000-0800)/", "DiscoveryDate" => "/Date(1764547200000)/",
                         "DocumentSize" => 2048, "AnchorCount" => 3, "TotalChildUrlCount" => 0, "IsPage" => true})
    answer(unseen.url, {"HttpStatus" => 0, "LastCrawledDate" => "/Date(-62135568000000)/", "DocumentSize" => 0})

    expect(sync.summary).to eq("2 created, 0 updated, 0 unchanged, 0 failed")
    expect(crawled.reload.bing_url_info).to have_attributes(state: "crawled", http_status: 200, last_crawled_at: Time.utc(2026, 12, 1, 8),
      discovered_at: Time.utc(2025, 12, 1), document_size: 2048, anchor_count: 3, is_page: true)
    expect(unseen.reload.bing_url_info).to have_attributes(state: "not_crawled", http_status: nil, last_crawled_at: nil)
  end

  it "checks never-checked pages first, then the stalest, up to the limit, and skips removed ones" do
    stale = page("/stale")
    fresh = page("/fresh")
    never = page("/never")
    page("/gone", removed_from_sitemap_at: Time.utc(2026, 12, 2))
    Bing::UrlInfo.create!(crawled_page: stale, url: stale.url, fetched_at: 3.days.ago)
    Bing::UrlInfo.create!(crawled_page: fresh, url: fresh.url, fetched_at: 1.hour.ago)
    allow(client).to receive(:get).and_return({"HttpStatus" => 200})

    sync(limit: 2)

    expect(client).to have_received(:get).with("GetUrlInfo", siteUrl: site, url: never.url).ordered
    expect(client).to have_received(:get).with("GetUrlInfo", siteUrl: site, url: stale.url).ordered
    expect(client).to have_received(:get).twice
  end

  it "keeps a refusal on the page and stops after a few in a row" do
    pages = Array.new(4) { |index| page("/p#{index}") }
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "InvalidApiKey (HTTP 400)")

    result = sync

    expect(result.errors.size).to eq(described_class::MAX_CONSECUTIVE_ERRORS)
    expect(Bing::UrlInfo.where(error: "InvalidApiKey (HTTP 400)").count).to eq(described_class::MAX_CONSECUTIVE_ERRORS)
    expect(pages.count { |found| found.reload.bing_url_info.nil? }).to eq(1)
  end

  it "stops at the first throttle without marking the page, so it goes first next run" do
    first = page("/a-first")
    throttled = page("/b-throttled")
    page("/c-later")
    answer(first.url, {"HttpStatus" => 200})
    allow(client).to receive(:get).with("GetUrlInfo", siteUrl: site, url: throttled.url)
      .and_raise(Bing::ApiClient::Error, "ERROR!!! ThrottleHost (HTTP 400)")

    result = sync

    expect(result.errors).to eq([described_class::THROTTLED])
    expect(throttled.reload.bing_url_info).to be_nil
    expect(client).to have_received(:get).twice
  end

  it "checks only the pages asked for" do
    asked = page("/asked")
    page("/other")
    answer(asked.url, {"HttpStatus" => 404})

    sync(ids: [asked.id])

    expect(asked.reload.bing_url_info.state).to eq("failed")
    expect(client).to have_received(:get).once
  end
end
