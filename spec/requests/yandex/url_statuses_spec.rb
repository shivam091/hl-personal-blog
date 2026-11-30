# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex URL status", type: :request do
  def status(path, **attributes)
    page = SitemapPage.create!(url: "https://example.com/post/#{path}", last_modified_at: Time.utc(2026, 12, 1))
    Yandex::UrlStatus.create!(sitemap_page: page, url: page.url, fetched_at: 1.hour.ago, **attributes)
  end

  before do
    status("found", state: "in_search", title: "Found it")
    status("poor", state: "excluded", excluded_reason: "LOW_QUALITY")
    status("moved", state: "excluded", excluded_reason: "BRAND_NEW_CODE", target_url: "https://example.com/post/target")
  end

  it "lists each page's state, with the reason for an excluded one" do
    get yandex_url_statuses_path

    expect(response.body).to include("/post/found", "Found it", "Low quality", "BRAND_NEW_CODE", "Leads to https://example.com/post/target")
  end

  it "shows the HTTP status once, in its own column" do
    status("broken", state: "crawled", http_status: 404)

    get yandex_url_statuses_path(q: "broken")

    cells = Nokogiri::HTML5(response.body).css("tbody tr td").map { |cell| cell.text.strip }
    expect(cells).to include("Crawled, not in search", "404")
  end

  it "narrows by state and by reason" do
    get yandex_url_statuses_path(state: "in_search")
    expect(response.body).to include("/post/found")
    expect(response.body).not_to include("/post/poor")

    get yandex_url_statuses_path(reason: "LOW_QUALITY")
    expect(response.body).to include("/post/poor")
    expect(response.body).not_to include("/post/moved")
  end

  it "exports the list" do
    get yandex_url_statuses_path(format: :csv, reason: "LOW_QUALITY")

    expect(CSV.parse(response.body).drop(1).map { |row| row.first(3) }).to eq([["https://example.com/post/poor", "Excluded", "Low quality"]])
  end

  it "queues a sync" do
    expect { post sync_yandex_url_statuses_path }.to change(SyncRequest, :count).by(1)

    expect(Yandex::SyncJob).to have_been_enqueued.with(only: ["url_statuses"], request_id: SyncRequest.latest("yandex_url_statuses").id.to_s)
  end
end
