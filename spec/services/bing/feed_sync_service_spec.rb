# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::FeedSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }

  def sync
    described_class.call(site: site, client: client)
  end

  it "creates and updates feeds, keeping ones Bing no longer lists" do
    gone = Bing::Feed.create!(url: "https://blog.example.com/old.xml")
    known = Bing::Feed.create!(
      url: "https://blog.example.com/atom.xml",
      status: "Pending"
    )
    allow(client).to receive(:get).with("GetFeeds", siteUrl: site).and_return([
      {
        "Url" => "https://blog.example.com/sitemap.xml",
        "Type" => "Sitemap",
        "Status" => "Success",
        "UrlCount" => 42,
        "FileSize" => 2048,
        "Compressed" => false,
        "Submitted" => "/Date(1764547200000)/",
        "LastCrawled" => "/Date(1765152000000-0800)/"
      },
      {
        "Url" => known.url,
        "Type" => "Atom",
        "Status" => "Success",
        "UrlCount" => 10
      }
    ])

    expect(sync.summary).to eq("1 created, 1 updated, 0 unchanged, 0 failed")
    sitemap = Bing::Feed.find_by(url: "https://blog.example.com/sitemap.xml")
    expect(sitemap).to have_attributes(
      feed_type: "Sitemap",
      status: "Success",
      url_count: 42,
      file_size: 2048,
      submitted_at: Time.utc(2025, 12, 1),
      last_crawled_at: Time.utc(2025, 12, 8)
    )
    expect(known.reload.status).to eq("Success")
    expect(gone.reload).to be_persisted
  end

  it "counts an unchanged feed as unchanged" do
    entry = {
      "Url" => "https://blog.example.com/sitemap.xml",
      "Status" => "Success",
      "LastCrawled" => "/Date(1765152000000)/"
    }
    allow(client).to receive(:get).and_return([entry])
    sync

    expect(sync.summary).to eq("0 created, 0 updated, 1 unchanged, 0 failed")
  end

  it "reports Bing's refusal" do
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "InvalidApiKey (HTTP 400)")

    expect(sync.errors).to eq(["Bing sitemaps: InvalidApiKey (HTTP 400)"])
  end

  it "says when no key is configured" do
    result = described_class.call(site: site, client: Bing::ApiClient.new(api_key: nil))

    expect(result.errors).to eq([Bing::ApiClient::NOT_CONFIGURED])
  end
end
