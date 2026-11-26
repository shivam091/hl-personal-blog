# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing crawl issues", type: :request do
  let(:page) { Nokogiri::HTML5(response.body) }

  it "lists the latest day's issues, blocked URLs and settings, with the days before" do
    Bing::CrawlIssue.create!(
      date: Date.new(2026, 12, 20),
      url: "https://example.com/fixed",
      issues: 4
    )
    Bing::CrawlIssue.create!(
      date: Date.new(2026, 12, 21),
      url: "https://example.com/gone",
      http_code: 404,
      issues: 36,
      in_links: 2
    )
    Bing::BlockedUrl.create!(
      date: Date.new(2026, 12, 21),
      url: "https://example.com/old/",
      entity_type: "directory",
      request_type: "full_removal"
    )
    Bing::CrawlSetting.create!(
      date: Date.new(2026, 12, 21),
      crawl_rate: [5] * 24,
      crawl_boost_enabled: false
    )

    get bing_crawl_issues_path

    issues = page.css("section[aria-labelledby=crawl-issues] tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }
    end
    expect(issues).to eq([["https://example.com/gone", "4xx (client error), Contains malware", "404", "2"]])
    expect(page.css("section[aria-labelledby=issue-days] tbody tr").size).to eq(2)
    expect(page.at_css("section[aria-labelledby=blocked-urls] tbody").text).to include("https://example.com/old/", "Directory", "Full removal")
    expect(page.at_css("section[aria-labelledby=crawl-settings]").text).to include("Crawl boost on", "No", "00:00\u00A05")
  end

  it "gives the errors Bing counted when it names no page" do
    allow(Bing::ApiClient).to receive(:site_url).and_return("https://example.com/")
    Bing::CrawlSetting.create!(
      date: Date.new(2026, 12, 21),
      crawl_rate: [5] * 24
    )
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 20), crawl_errors: 9)
    Bing::CrawlStat.create!(
      date: Date.new(2026, 12, 21),
      crawl_errors: 2,
      code_4xx: 1,
      other_codes: 7
    )

    get bing_crawl_issues_path

    card = page.at_css("section[aria-labelledby=crawl-issues]")
    expect(card.css("li").map { |item| item.text.squish }).to eq(["Crawl errors: 2", "4xx (client error): 1"])
    expect(card.at_css("a[target=_blank]")["href"]).to eq("https://www.bing.com/webmasters/siteexplorer?siteUrl=https%3A%2F%2Fexample.com%2F")
  end

  it "says there are none when Bing counted no errors either" do
    Bing::CrawlSetting.create!(
      date: Date.new(2026, 12, 21),
      crawl_rate: [5] * 24
    )
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 21), code_2xx: 4)

    get bing_crawl_issues_path

    expect(page.at_css("section[aria-labelledby=crawl-issues]").text).to include("Bing lists no crawl issues.")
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
