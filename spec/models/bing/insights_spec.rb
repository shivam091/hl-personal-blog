# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::Insights do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  let(:period) { Period.new({from: "2026-12-05", to: "2026-12-18"}) }
  let(:insights) { described_class.new(period) }

  def stat(**attributes)
    Bing::Stat.create!(**attributes)
  end

  it "takes clicks and impressions from the site's days and position from the queries" do
    stat(report: "site", date: Date.new(2026, 12, 10), clicks: 8, impressions: 200)
    stat(report: "site", date: Date.new(2026, 12, 11), clicks: 2, impressions: 100)
    stat(report: "query", date: Date.new(2026, 12, 11), query: "css grid", clicks: 3, impressions: 30, position: 4.0)
    stat(report: "query", date: Date.new(2026, 12, 11), query: "git rebase", clicks: 1, impressions: 10, position: 8.0)

    totals = insights.totals

    expect(totals).to have_attributes(clicks: 10, impressions: 300)
    expect(totals.ctr).to be_within(0.0001).of(10.0 / 300)
    expect(totals.position).to eq(5.0)
    expect(insights.daily(:clicks)[5..6]).to eq([8, 2])
    expect(insights.daily(:clicks).first).to be_nil
  end

  it "reads its queries as Google insights does, quick wins included" do
    stat(report: "query", date: Date.new(2026, 12, 11), query: "css grid", clicks: 2, impressions: 80, position: 9.0)
    stat(report: "query", date: Date.new(2026, 12, 18), query: "css grid", clicks: 1, impressions: 40, position: 12.0)
    stat(report: "query", date: Date.new(2026, 12, 11), query: "git rebase", clicks: 9, impressions: 60, position: 1.5)

    expect(insights.top_queries.map { |row| row[:query] }).to eq(["git rebase", "css grid"])
    expect(insights.opportunities.map { |row| row[:query] }).to eq(["css grid"])
    expect(insights.opportunities.first.position).to eq(10.0)
  end

  it "says when a period holds the site's days but none of the weekly reports" do
    stat(report: "site", date: Date.new(2026, 12, 15), clicks: 1, impressions: 10)
    stat(report: "query", date: Date.new(2026, 12, 11), query: "css grid", clicks: 1, impressions: 10)

    expect(described_class.new(Period.new({from: "2026-12-14", to: "2026-12-17"})).weekly_gap?).to be(true)
    expect(described_class.new(Period.new({from: "2026-12-08", to: "2026-12-17"})).weekly_gap?).to be(false)
  end

  it "buckets pages by Bing's last crawl and lists those changed since, most read first" do
    read = SitemapPage.create!(
      url: "https://blog.example.com/read",
      last_modified_at: Time.utc(2026, 12, 10)
    )
    quiet = SitemapPage.create!(
      url: "https://blog.example.com/quiet",
      last_modified_at: Time.utc(2026, 12, 10)
    )
    current = SitemapPage.create!(
      url: "https://blog.example.com/current",
      last_modified_at: Time.utc(2026, 11, 1)
    )
    never = SitemapPage.create!(
      url: "https://blog.example.com/never",
      last_modified_at: Time.utc(2026, 11, 1)
    )
    Bing::UrlInfo.create!(
      sitemap_page: read,
      url: read.url,
      last_crawled_at: Time.utc(2026, 12, 1)
    )
    Bing::UrlInfo.create!(
      sitemap_page: quiet,
      url: quiet.url,
      last_crawled_at: Time.utc(2026, 11, 25)
    )
    Bing::UrlInfo.create!(
      sitemap_page: current,
      url: current.url,
      last_crawled_at: Time.utc(2026, 12, 15)
    )
    Bing::UrlInfo.create!(sitemap_page: never, url: never.url)

    expect(insights.crawl_ages).to include("Under a week" => 1, "1–4 weeks" => 2, IndexCoverage::NEVER_CRAWLED => 1)
    expect(insights.changed_since_crawl("/read" => 5).map { |row| row.page.url }).to eq([read.url, quiet.url])
  end

  it "draws a page by the week its figures are from rather than the day Bing dates them" do
    stat(report: "page", date: Date.new(2026, 12, 11), page_path: "/a", clicks: 2, impressions: 5, position: 4.0)
    stat(report: "page", date: Date.new(2026, 12, 18), page_path: "/b", impressions: 5)

    expect(insights.page_weekly("/a")).to eq(
      weeks: [Date.new(2026, 12, 4), Date.new(2026, 12, 11)],
      figures: {
        clicks: [2, 0],
        impressions: [5, 0],
        position: [4.0, nil]
      }
    )
    expect(insights.page_weekly("/a", Period.new({from: "2026-12-01", to: "2026-12-03"}))).to eq({})
  end
end
