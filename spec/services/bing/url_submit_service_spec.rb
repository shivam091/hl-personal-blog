# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::UrlSubmitService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:site) { "https://blog.example.com/" }

  def quota(daily)
    allow(client).to receive(:get).with("GetUrlSubmissionQuota", siteUrl: site).and_return({
      "DailyQuota" => daily,
      "MonthlyQuota" => 100
    })
  end

  def submit(urls = nil)
    described_class.call(urls: urls, site: site, client: client)
  end

  it "sends what today's quota allows and names the rest" do
    quota(2)
    allow(client).to receive(:post)
    urls = %w[a b c].map { |path| "https://blog.example.com/#{path}" }

    result = submit(urls)

    expect(client).to have_received(:post).with("SubmitUrlBatch", siteUrl: site, urlList: urls.first(2))
    expect(result.created).to eq(2)
    expect(result.errors).to eq(["Bing's daily quota allows 2 more, so 1 of 3 weren't sent. Send them tomorrow, or use IndexNow."])
    expect(Bing::UrlSubmission.accepted.pluck(:url)).to match_array(urls.first(2))
  end

  it "sends nothing once the quota is spent" do
    quota(0)
    allow(client).to receive(:post)

    expect(submit(["https://blog.example.com/a"]).errors.first).to start_with("Bing's daily URL submission quota is used up")
    expect(client).not_to have_received(:post)
  end

  it "keeps Bing's refusal on each URL" do
    quota(10)
    allow(client).to receive(:post).and_raise(Bing::ApiClient::Error, "InvalidUrl (HTTP 400)")

    result = submit(["https://blog.example.com/a"])

    expect(result.errors).to eq(["Bing refused 1 URL: InvalidUrl (HTTP 400)"])
    expect(Bing::UrlSubmission.all.sole).to have_attributes(url: "https://blog.example.com/a", error: "InvalidUrl (HTTP 400)")
  end

  it "sends the waiting pages when given none" do
    quota(10)
    allow(client).to receive(:post)
    sent = SitemapPage.create!(
      url: "https://blog.example.com/sent",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    changed = SitemapPage.create!(
      url: "https://blog.example.com/changed",
      last_modified_at: Time.utc(2026, 12, 10)
    )
    fresh = SitemapPage.create!(
      url: "https://blog.example.com/new",
      last_modified_at: Time.utc(2026, 12, 12)
    )
    SitemapPage.create!(
      url: "https://blog.example.com/gone",
      last_modified_at: Time.utc(2026, 12, 1),
      removed_from_sitemap_at: Time.utc(2026, 12, 2)
    )
    Bing::UrlSubmission.create!(
      url: sent.url,
      submitted_at: Time.utc(2026, 12, 5)
    )
    Bing::UrlSubmission.create!(
      url: changed.url,
      submitted_at: Time.utc(2026, 12, 5)
    )

    submit

    expect(client).to have_received(:post).with("SubmitUrlBatch", siteUrl: site, urlList: [fresh.url, changed.url])
  end
end
