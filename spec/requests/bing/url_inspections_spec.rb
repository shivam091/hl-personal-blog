# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing URL inspection", type: :request do
  let(:crawled) { CrawledPage.create!(url: "https://example.com/post/crawled", last_modified_at: Time.utc(2026, 12, 1)) }
  let(:missing) { CrawledPage.create!(url: "https://example.com/post/missing", last_modified_at: Time.utc(2026, 12, 1)) }

  before do
    Bing::UrlInfo.create!(crawled_page: crawled, url: crawled.url, http_status: 200, last_crawled_at: Time.utc(2026, 12, 5), fetched_at: 1.day.ago)
    Bing::UrlInfo.create!(crawled_page: missing, url: missing.url, http_status: 404, fetched_at: 1.day.ago)
    CrawledPage.create!(url: "https://example.com/post/unchecked", last_modified_at: Time.utc(2026, 12, 2))
  end

  it "lists what Bing knows, filterable by state, and the pages not checked yet" do
    get bing_url_inspections_path

    expect(response.body).to include("/post/crawled", "/post/missing", "Not checked yet (1)", "/post/unchecked")

    get bing_url_inspections_path(state: "failed")
    expect(response.body).to include("/post/missing")
    expect(response.body).not_to include("/post/crawled")
  end

  it "exports the list" do
    get bing_url_inspections_path(format: :csv, state: "crawled")

    rows = CSV.parse(response.body)
    expect(rows.first.first(3)).to eq(["URL", "State", "HTTP status"])
    expect(rows.drop(1).map { |row| row.first(3) }).to eq([["https://example.com/post/crawled", "Crawled", "200"]])
  end

  it "queues the next batch" do
    expect { post sync_bing_url_inspections_path }.to change(SyncRequest, :count).by(1)
    request = SyncRequest.find_by(kind: "bing_url_inspections")
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["url_inspections"], limit: Bing::UrlInfoSyncService::DEFAULT_LIMIT,
      request_id: request.id.to_s)
  end

  it "queues the pages ticked" do
    post inspect_selected_bing_url_inspections_path, params: {ids: [missing.id.to_s]}

    request = SyncRequest.find_by(kind: "bing_url_inspections")
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["url_inspections"], ids: [missing.id.to_s], request_id: request.id.to_s)
  end

  it "asks for a selection first" do
    post inspect_selected_bing_url_inspections_path

    expect(flash[:alert]).to eq("Select the pages to check first.")
  end
end
