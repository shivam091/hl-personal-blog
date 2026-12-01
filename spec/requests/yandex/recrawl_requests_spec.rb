# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex re-crawl requests", type: :request do
  before do
    allow(Yandex::RecrawlSubmitService).to receive(:quota).and_return(Yandex::RecrawlSubmitService::Quota.new(
      daily: 30,
      left: 28
    ))
    allow(Blog).to receive(:url).and_return("https://blog.example.com")
  end

  it "shows the quota, the waiting count and what came of each request" do
    Yandex::RecrawlRequest.create!(
      task_id: "one",
      url: "https://blog.example.com/post/done",
      state: "DONE",
      requested_at: 1.day.ago
    )
    Yandex::RecrawlRequest.create!(
      url: "https://blog.example.com/post/refused",
      state: "REFUSED",
      requested_at: 1.day.ago,
      error: "INVALID_URL"
    )
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get yandex_recrawl_requests_path

    expect(response.body).to include("/post/done", "Crawled", "/post/refused", "INVALID_URL", "Waiting: 1 page")
    expect(Nokogiri::HTML5(response.body).text.squish).to include("28 of 30")

    get yandex_recrawl_requests_path(state: "refused")
    expect(response.body).not_to include("/post/done")
  end

  it "charts the requests, and nothing before the first" do
    get yandex_recrawl_requests_path
    expect(Nokogiri::HTML5(response.body).at_css("#history")).to be_nil

    Yandex::RecrawlRequest.create!(
      task_id: "one",
      url: "https://blog.example.com/post/done",
      state: "DONE",
      requested_at: 1.day.ago
    )
    get yandex_recrawl_requests_path
    expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=history]").text).to include("Requests per day", "Crawled")
  end

  it "fills in the waiting pages on asking" do
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get yandex_recrawl_requests_path(fill: "waiting")

    expect(Nokogiri::HTML5(response.body).at_css("textarea").text.strip).to eq("https://blog.example.com/post/new")
  end

  it "queues the URLs given" do
    post yandex_recrawl_requests_path, params: {yandex_url_list: {urls: "https://blog.example.com/a\nhttps://blog.example.com/a\nhttps://blog.example.com/b"}}

    request = SyncRequest.find_by(kind: "yandex_recrawl_submission")
    expect(Yandex::RecrawlSubmitJob).to have_been_enqueued
      .with(urls: ["https://blog.example.com/a", "https://blog.example.com/b"], request_id: request.id.to_s)
    expect(response).to redirect_to(yandex_recrawl_requests_path)
  end

  it "refuses URLs off the blog, or too many at once, without spending the quota" do
    post yandex_recrawl_requests_path, params: {yandex_url_list: {urls: "https://elsewhere.example/a"}}

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("URLs must be on blog.example.com")

    post yandex_recrawl_requests_path, params: {
      yandex_url_list: {
        urls: (1..101).map { |number| "https://blog.example.com/#{number}" }.join("\n")
      }
    }

    expect(CGI.unescapeHTML(response.body)).to include("URLs can't be more than 100 at once")
    expect(Yandex::RecrawlSubmitJob).not_to have_been_enqueued
  end

  it "exports the list" do
    Yandex::RecrawlRequest.create!(
      task_id: "one",
      url: "https://blog.example.com/a",
      state: "FAILED",
      requested_at: Time.utc(2026, 12, 1)
    )

    get yandex_recrawl_requests_path(format: :csv)

    expect(CSV.parse(response.body).last).to eq(["https://blog.example.com/a", "Couldn't be crawled", "2026-12-01T00:00:00Z", nil])
  end

  it "queues a sync" do
    expect { post sync_yandex_recrawl_requests_path }.to change(SyncRequest, :count).by(1)

    expect(Yandex::SyncJob).to have_been_enqueued.with(only: ["recrawls"], request_id: SyncRequest.latest("yandex_recrawls").id.to_s)
  end
end
