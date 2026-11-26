# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::CrawlIssueSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }
  let(:today) { Date.new(2026, 12, 23) }

  def sync(date: today)
    described_class.call(site: site, client: client, date: date)
  end

  def answer(issues: [], blocked: [], settings: {"CrawlRate" => [5] * 24})
    allow(client).to receive(:get).with("GetCrawlIssues", siteUrl: site).and_return(issues)
    allow(client).to receive(:get).with("GetBlockedUrls", siteUrl: site).and_return(blocked)
    allow(client).to receive(:get).with("GetCrawlSettings", siteUrl: site).and_return(settings)
  end

  it "keeps today's copy of each page's issues, blocked URLs and crawl settings" do
    answer(
      issues: [
        {
          "HttpCode" => 404,
          "Issues" => 36,
          "Url" => "https://blog.example.com/gone",
          "InLinks" => 2
        }
      ],
      blocked: [
        {
          "Date" => "/Date(1797494400000-0800)/",
          "DaysToExpire" => 80,
          "EntityType" => 1,
          "RequestType" => 0,
          "Url" => "https://blog.example.com/old/"
        }
      ],
      settings: {
        "CrawlRate" => [5] * 24,
        "CrawlBoostAvailable" => false,
        "CrawlBoostEnabled" => false
      }
    )

    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")
    expect(Bing::CrawlIssue.find_by(date: today)).to have_attributes(url: "https://blog.example.com/gone", http_code: 404, issues: 36, in_links: 2)
    expect(Bing::CrawlIssue.find_by(date: today).issue_labels).to eq(["4xx (client error)", "Contains malware"])
    expect(Bing::BlockedUrl.find_by(date: today))
      .to have_attributes(entity_type: "directory", request_type: "cache_only", blocked_on: Date.new(2026, 12, 17), days_to_expire: 80)
    expect(Bing::CrawlSetting.find_by(date: today)).to have_attributes(crawl_rate: [5] * 24, crawl_boost_available: false)
  end

  it "keeps earlier days' copies, so an issue Bing dropped still shows when it was there" do
    Bing::CrawlIssue.create!(
      date: today - 1,
      url: "https://blog.example.com/gone",
      issues: 4
    )
    answer

    sync

    expect(Bing::CrawlIssue.pluck(:date)).to eq([today - 1])
  end

  it "adds to the day's copy when synced again the same day, keeping issues Bing no longer lists" do
    Bing::CrawlIssue.create!(
      date: today,
      url: "https://blog.example.com/fixed",
      issues: 4
    )
    answer(issues: [
      {
        "HttpCode" => 500,
        "Issues" => 8,
        "Url" => "https://blog.example.com/broken",
        "InLinks" => 0
      }
    ])

    sync

    expect(Bing::CrawlIssue.where(date: today).pluck(:url)).to contain_exactly("https://blog.example.com/fixed", "https://blog.example.com/broken")
  end

  it "lists only what the last read gave, and nothing once Bing has cleared it" do
    Bing::CrawlIssue.create!(
      date: today - 1,
      url: "https://blog.example.com/gone",
      issues: 4
    )
    expect(Bing::CrawlIssue.latest.pluck(:url)).to eq(["https://blog.example.com/gone"])

    answer
    sync

    expect(Bing::CrawlIssue.latest.to_a).to be_empty
    expect(Bing::CrawlIssue.latest_date).to eq(today)
    expect(Bing::CrawlIssue.count).to eq(1)
  end

  it "reads a crawl rate sent as base64, as Bing's XML has it" do
    answer(settings: {"CrawlRate" => Base64.strict_encode64([5].pack("C") * 24)})

    sync

    expect(Bing::CrawlSetting.find_by(date: today).crawl_rate).to eq([5] * 24)
  end

  it "still copies the other reports when Bing refuses one" do
    answer
    allow(client).to receive(:get).with("GetBlockedUrls", siteUrl: site).and_raise(Bing::ApiClient::Error, "InternalError (HTTP 500)")

    result = sync

    expect(result.errors).to eq(["Bing blocked URLs: InternalError (HTTP 500)"])
    expect(Bing::CrawlSetting.count).to eq(1)
  end

  it "says a refused key once rather than for every report" do
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "InvalidApiKey (HTTP 400)")

    expect(sync.errors).to eq(["Bing crawl issues: InvalidApiKey (HTTP 400)"])
  end

  it "says when no key is configured" do
    result = described_class.call(site: site, client: Bing::ApiClient.new(api_key: nil))

    expect(result.errors).to eq([Bing::ApiClient::NOT_CONFIGURED])
  end
end
