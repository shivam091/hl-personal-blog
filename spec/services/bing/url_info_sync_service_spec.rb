# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::UrlInfoSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }

  def page(path, **fields)
    SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: Time.utc(2026, 12, 1),
      **fields
    )
  end

  def answer(url, info)
    allow(client).to receive(:get).with("GetUrlInfo", siteUrl: site, url: url).and_return(info)
  end

  # Real sleeps would add minutes to the suite for pacing alone.
  let(:sleeps) { [] }

  def sync(**options)
    described_class.call(
      site: site,
      client: client,
      pace: 0,
      sleeper: ->(seconds) { sleeps << seconds },
      **options
    )
  end

  def bing_error(message, status: nil)
    Bing::ApiClient::Error.new(message, status: status)
  end

  def timeout_error
    bing_error("Failed to open TCP connection to ssl.bing.com:443 (user specified timeout for ssl.bing.com port 443)")
  end

  def throttle_error
    bing_error("ERROR!!! ThrottleHost (HTTP 400)", status: 400)
  end

  # Bing usually recovers after a failure or two, the case retries exist for.
  def answer_after(failures, error, info = {"HttpStatus" => 200})
    calls = 0
    allow(client).to receive(:get) {
      (calls += 1) <= failures ? raise(error) : info
    }
  end

  it "keeps what Bing knows of each page, reading 0 and its no-date as unknown" do
    crawled = page("/crawled")
    unseen = page("/unseen")
    answer(crawled.url, {
      "HttpStatus" => 200,
      "LastCrawledDate" => "/Date(1796112000000-0800)/",
      "DiscoveryDate" => "/Date(1764547200000)/",
      "DocumentSize" => 2048,
      "AnchorCount" => 3,
      "TotalChildUrlCount" => 0,
      "IsPage" => true
    })
    answer(unseen.url, {
      "HttpStatus" => 0,
      "LastCrawledDate" => "/Date(-62135568000000)/",
      "DocumentSize" => 0
    })

    expect(sync.summary).to eq("2 created, 0 updated, 0 unchanged, 0 failed")
    expect(crawled.reload.bing_url_info).to have_attributes(
      state: "crawled",
      http_status: 200,
      last_crawled_at: Time.utc(2026, 12, 1, 8),
      discovered_at: Time.utc(2025, 12, 1),
      document_size: 2048,
      anchor_count: 3,
      is_page: true
    )
    expect(unseen.reload.bing_url_info).to have_attributes(state: "not_crawled", http_status: nil, last_crawled_at: nil)
  end

  it "checks never-checked pages first, then the stalest, up to the limit, and skips removed ones" do
    stale = page("/stale")
    fresh = page("/fresh")
    never = page("/never")
    page("/gone", removed_from_sitemap_at: Time.utc(2026, 12, 2))
    Bing::UrlInfo.create!(
      sitemap_page: stale,
      url: stale.url,
      fetched_at: 3.days.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: fresh,
      url: fresh.url,
      fetched_at: 1.hour.ago
    )
    allow(client).to receive(:get).and_return({"HttpStatus" => 200})

    sync(limit: 2)

    expect(client).to have_received(:get).with("GetUrlInfo", siteUrl: site, url: never.url).ordered
    expect(client).to have_received(:get).with("GetUrlInfo", siteUrl: site, url: stale.url).ordered
    expect(client).to have_received(:get).twice
  end

  it "keeps a refusal on the page without asking again and stops after a few in a row" do
    pages = Array.new(4) { |index| page("/p#{index}") }
    allow(client).to receive(:get).and_raise(bing_error("InvalidApiKey (HTTP 400)", status: 400))

    result = sync

    expect(result.errors.size).to eq(described_class::MAX_CONSECUTIVE_ERRORS)
    expect(Bing::UrlInfo.where(error: "InvalidApiKey (HTTP 400)").count).to eq(described_class::MAX_CONSECUTIVE_ERRORS)
    expect(pages.count { |found| found.reload.bing_url_info.nil? }).to eq(1)
    expect(client).to have_received(:get).exactly(described_class::MAX_CONSECUTIVE_ERRORS).times
    expect(sleeps).to be_empty
  end

  it "spaces lookups by the pace from the start of each, so a slow answer isn't waited out twice" do
    3.times { |index| page("/p#{index}") }
    now = 0.0
    answer_times = [2, 9, 1]
    allow(client).to receive(:get) do
      now += answer_times.shift
      {"HttpStatus" => 200}
    end
    sleeper = lambda do |seconds|
      sleeps << seconds
      now += seconds
    end

    described_class.call(
      site: site,
      client: client,
      pace: 6,
      sleeper: sleeper,
      clock: -> {
        now
      }
    )

    expect(sleeps).to eq([4])
    expect(client).to have_received(:get).thrice
  end

  it "asks again after a timeout, waiting longer each time, and keeps the answer" do
    asked = page("/slow")
    answer_after(2, timeout_error)

    result = sync

    expect(result.summary).to eq("1 created, 0 updated, 0 unchanged, 0 failed")
    expect(asked.reload.bing_url_info).to have_attributes(http_status: 200, error: nil)
    expect(sleeps).to eq([described_class::RETRY_WAIT, described_class::RETRY_WAIT * 2])
  end

  it "asks again after Bing's unexplained 400 and a server error" do
    page("/flaky")
    calls = 0
    errors = [bing_error("ERROR!!! UnknownError (HTTP 400)", status: 400), bing_error("the server responded with status 503", status: 503)]
    allow(client).to receive(:get) {
      if (calls += 1) <= errors.size
        raise(errors[calls - 1])
      else
        {"HttpStatus" => 200}
      end
    }

    expect(sync.errors).to be_empty
    expect(client).to have_received(:get).thrice
  end

  it "keeps the error on a page that keeps timing out and moves on to the next" do
    stuck = page("/a-stuck")
    fine = page("/b-fine")
    allow(client).to receive(:get).with("GetUrlInfo", siteUrl: site, url: stuck.url).and_raise(timeout_error)
    answer(fine.url, {"HttpStatus" => 200})

    result = sync

    expect(result.errors).to eq(["Bing URL info of #{stuck.url}: #{timeout_error.message}"])
    expect(stuck.reload.bing_url_info.error).to eq(timeout_error.message)
    expect(fine.reload.bing_url_info.http_status).to eq(200)
    expect(client).to have_received(:get).with("GetUrlInfo", siteUrl: site, url: stuck.url).exactly(described_class::ATTEMPTS).times
  end

  it "waits out a throttle and carries on" do
    page("/throttled")
    answer_after(1, throttle_error)

    expect(sync.errors).to be_empty
    expect(sleeps).to eq([described_class::THROTTLE_WAIT])
  end

  it "stops when Bing keeps throttling, without marking the page, so it goes first next run" do
    first = page("/a-first")
    throttled = page("/b-throttled")
    page("/c-later")
    answer(first.url, {"HttpStatus" => 200})
    allow(client).to receive(:get).with("GetUrlInfo", siteUrl: site, url: throttled.url).and_raise(throttle_error)

    result = sync

    expect(result.errors).to eq([described_class::THROTTLED])
    expect(throttled.reload.bing_url_info).to be_nil
    expect(client).to have_received(:get).exactly(1 + described_class::ATTEMPTS).times
    expect(sleeps).to eq([described_class::THROTTLE_WAIT] * (described_class::ATTEMPTS - 1))
  end

  it "reports progress every few pages and at the end" do
    11.times { |index| page("/p#{index.to_s.rjust(2, "0")}") }
    allow(client).to receive(:get).and_return({"HttpStatus" => 200})
    reported = []

    sync(progress: ->(done, total) { reported << [done, total] })

    expect(reported).to eq([[10, 11], [11, 11]])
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
