# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing crawl issues", type: :request do
  let(:page) { Nokogiri::HTML5(response.body) }

  it "lists the latest day's issues, blocked URLs and settings, with the days before" do
    Bing::CrawlIssue.create!(date: Date.new(2026, 12, 20), url: "https://example.com/fixed", issues: 4)
    Bing::CrawlIssue.create!(date: Date.new(2026, 12, 21), url: "https://example.com/gone", http_code: 404, issues: 36, in_links: 2)
    Bing::BlockedUrl.create!(date: Date.new(2026, 12, 21), url: "https://example.com/old/", entity_type: "directory", request_type: "full_removal")
    Bing::CrawlSetting.create!(date: Date.new(2026, 12, 21), crawl_rate: [5] * 24, crawl_boost_enabled: false)

    get bing_crawl_issues_path

    issues = page.css("section[aria-labelledby=crawl-issues] tbody tr").map { |row| row.css("td").map { |cell| cell.text.squish } }
    expect(issues).to eq([["https://example.com/gone", "4xx (client error), Contains malware", "404", "2"]])
    expect(page.css("section[aria-labelledby=issue-days] tbody tr").size).to eq(2)
    expect(page.at_css("section[aria-labelledby=blocked-urls] tbody").text).to include("https://example.com/old/", "Directory", "Full removal")
    expect(page.at_css("section[aria-labelledby=crawl-settings]").text).to include("Crawl boost on", "No", "00:00 5")
  end

  it "says when nothing has been synced yet" do
    get bing_crawl_issues_path

    expect(response.body).to include("No crawl issues synced yet")
  end

  it "queues a sync" do
    expect { post sync_bing_crawl_issues_path }.to change(SyncRequest, :count).by(1)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["crawl_issues"], request_id: SyncRequest.find_by(kind: "bing_crawl_issues").id.to_s)
    expect(response).to redirect_to(bing_crawl_issues_path)
  end
end
