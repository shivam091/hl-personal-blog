# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::LinkSyncService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }
  let(:today) { Date.new(2026, 12, 23) }
  let(:page) { "https://blog.example.com/svg" }

  def sync
    described_class.call(site: site, client: client, date: today, pause: 0)
  end

  it "keeps today's copy of the link counts and of the pages linking to each linked page" do
    allow(client).to receive(:get).with("GetLinkCounts", siteUrl: site, page: 0)
      .and_return({"Links" => [{"Count" => 2, "Url" => page}, {"Count" => 0, "Url" => "https://blog.example.com/"}], "TotalPages" => 1})
    allow(client).to receive(:get).with("GetUrlLinks", siteUrl: site, link: page, page: 0)
      .and_return({"Details" => [{"AnchorText" => "SVG tips", "Url" => "https://other.example/a"}], "TotalPages" => 2})
    allow(client).to receive(:get).with("GetUrlLinks", siteUrl: site, link: page, page: 1)
      .and_return({"Details" => [{"AnchorText" => "", "Url" => "https://other.example/b"}], "TotalPages" => 2})

    expect(sync.summary).to eq("4 created, 0 updated, 0 unchanged, 0 failed")
    expect(Bing::LinkCount.where(date: today).pluck(:url, :count)).to contain_exactly([page, 2], ["https://blog.example.com/", 0])
    expect(Bing::InboundLink.where(date: today).pluck(:source_url, :anchor_text))
      .to contain_exactly(["https://other.example/a", "SVG tips"], ["https://other.example/b", ""])
  end

  it "keeps the day with no links, so it reads as none rather than not synced" do
    Bing::LinkCount.create!(date: today - 1, url: page, count: 1)
    allow(client).to receive(:get).with("GetLinkCounts", siteUrl: site, page: 0).and_return({"Links" => [], "TotalPages" => 0})

    expect(sync.errors).to be_empty
    expect(Bing::LinkCount.pluck(:date)).to eq([today - 1])
  end

  it "stops when Bing throttles, keeping the counts it read" do
    allow(client).to receive(:get).with("GetLinkCounts", siteUrl: site, page: 0)
      .and_return({"Links" => [{"Count" => 1, "Url" => page}], "TotalPages" => 1})
    allow(client).to receive(:get).with("GetUrlLinks", any_args).and_raise(Bing::ApiClient::Error, "ThrottleHost (HTTP 400)")

    result = sync

    expect(result.errors).to eq([described_class::THROTTLED])
    expect(Bing::LinkCount.count).to eq(1)
  end

  it "reports Bing's refusal" do
    allow(client).to receive(:get).and_raise(Bing::ApiClient::Error, "InvalidApiKey (HTTP 400)")

    expect(sync.errors).to eq(["Bing inbound links: InvalidApiKey (HTTP 400)"])
  end
end
