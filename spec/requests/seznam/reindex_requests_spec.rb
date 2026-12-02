# encoding: UTF-8

require "rails_helper"

RSpec.describe "Seznam reindex requests", type: :request do
  before { allow(Blog).to receive(:url).and_return("https://blog.example.com") }

  it "shows what's left today, the waiting count and each request" do
    Seznam::ReindexRequest.create!(
      url: "https://blog.example.com/post/done",
      state: "crawled",
      requested_at: 1.hour.ago
    )
    Seznam::ReindexRequest.create!(
      url: "https://blog.example.com/post/refused",
      state: "refused",
      requested_at: 1.hour.ago,
      error: "No write access"
    )
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get seznam_reindex_requests_path

    expect(Nokogiri::HTML5(response.body).text.squish).to include("498 of 500", "Waiting: 1 page", "/post/done", "Crawled since", "No write access")

    get seznam_reindex_requests_path(state: "refused")
    expect(response.body).not_to include("/post/done")
  end

  it "fills in the waiting pages on asking" do
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get seznam_reindex_requests_path(fill: "waiting")

    expect(Nokogiri::HTML5(response.body).at_css("textarea").text.strip).to eq("https://blog.example.com/post/new")
  end

  it "queues the URLs given" do
    post seznam_reindex_requests_path, params: {seznam_url_list: {urls: "https://blog.example.com/a\nhttps://blog.example.com/a"}}

    request = SyncRequest.find_by(kind: "seznam_reindex_submission")
    expect(Seznam::ReindexSubmitJob).to have_been_enqueued.with(urls: ["https://blog.example.com/a"], request_id: request.id.to_s)
    expect(response).to redirect_to(seznam_reindex_requests_path)
  end

  it "refuses URLs off the blog, or too many at once" do
    post seznam_reindex_requests_path, params: {seznam_url_list: {urls: "https://elsewhere.example/a"}}
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("URLs must be on blog.example.com")

    post seznam_reindex_requests_path, params: {
      seznam_url_list: {
        urls: (1..101).map { |number| "https://blog.example.com/#{number}" }.join("\n")
      }
    }
    expect(CGI.unescapeHTML(response.body)).to include("URLs can't be more than 100 at once")
    expect(Seznam::ReindexSubmitJob).not_to have_been_enqueued
  end

  it "exports the list" do
    Seznam::ReindexRequest.create!(
      url: "https://blog.example.com/a",
      state: "sent",
      requested_at: Time.utc(2026, 12, 1)
    )

    get seznam_reindex_requests_path(format: :csv)

    expect(CSV.parse(response.body).last).to eq(["https://blog.example.com/a", "Waiting for Seznam", "2026-12-01T00:00:00Z", nil])
  end
end
