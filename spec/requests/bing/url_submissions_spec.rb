# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing URL submission", type: :request do
  before do
    allow(Bing::UrlSubmitService).to receive(:quota).and_return(Bing::UrlSubmitService::Quota.new(
      daily: 8,
      monthly: 90
    ))
    allow(Blog).to receive(:url).and_return("https://blog.example.com")
  end

  it "shows the quota, the waiting count and what was sent" do
    Bing::UrlSubmission.create!(
      url: "https://blog.example.com/post/sent",
      submitted_at: 1.day.ago
    )
    Bing::UrlSubmission.create!(
      url: "https://blog.example.com/post/refused",
      submitted_at: 1.day.ago,
      error: "InvalidUrl"
    )
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get bing_url_submissions_path

    expect(response.body).to include("/post/sent", "/post/refused", "InvalidUrl", "Waiting: 1 page")

    get bing_url_submissions_path(status: "refused")
    expect(response.body).not_to include("/post/sent")
  end

  it "fills in the waiting pages on asking" do
    SitemapPage.create!(
      url: "https://blog.example.com/post/new",
      last_modified_at: Time.utc(2026, 12, 1)
    )

    get bing_url_submissions_path(fill: "waiting")

    expect(Nokogiri::HTML5(response.body).at_css("textarea").text.strip).to eq("https://blog.example.com/post/new")
  end

  it "queues the URLs given" do
    post bing_url_submissions_path, params: {bing_url_list: {urls: "https://blog.example.com/a\nhttps://blog.example.com/a\nhttps://blog.example.com/b"}}

    request = SyncRequest.find_by(kind: "bing_url_submission")
    expect(Bing::UrlSubmitJob).to have_been_enqueued
      .with(urls: ["https://blog.example.com/a", "https://blog.example.com/b"], request_id: request.id.to_s)
    expect(response).to redirect_to(bing_url_submissions_path)
  end

  it "refuses URLs off the blog without spending the quota" do
    post bing_url_submissions_path, params: {bing_url_list: {urls: "https://elsewhere.example/a"}}

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("URLs must be on blog.example.com")
    expect(Bing::UrlSubmitJob).not_to have_been_enqueued
  end
end
