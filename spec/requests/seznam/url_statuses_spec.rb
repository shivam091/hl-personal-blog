# encoding: UTF-8

require "rails_helper"

RSpec.describe "Seznam URL status", type: :request do
  before do
    {"found" => "indexed", "poor" => "error"}.each do |path, state|
      page = SitemapPage.create!(
        url: "https://example.com/post/#{path}",
        last_modified_at: Time.utc(2026, 12, 1)
      )
      Seznam::UrlStatus.create!(
        sitemap_page: page,
        url: page.url,
        state: state,
        title: "Titled #{path}",
        fetched_at: 1.hour.ago
      )
    end
  end

  it "lists each page's state and narrows by it" do
    get seznam_url_statuses_path
    expect(CGI.unescapeHTML(response.body)).to include("/post/found", "Titled found", "In the index", "/post/poor")

    get seznam_url_statuses_path(state: "error")
    expect(response.body).to include("/post/poor")
    expect(response.body).not_to include("/post/found")
  end

  it "lists pages that have dropped out of the index" do
    Seznam::UrlStatus.find_by(url: "https://example.com/post/poor").update!(first_indexed_at: 2.days.ago)

    get seznam_url_statuses_path(state: "dropped")

    expect(response.body).to include("/post/poor")
    expect(response.body).not_to include("/post/found")
  end

  it "charts how the pages stand" do
    get seznam_url_statuses_path

    expect(response.body).to include("Pages by state", "Days since last crawl")
  end

  it "exports the list" do
    get seznam_url_statuses_path(format: :csv, q: "found")

    expect(CSV.parse(response.body).drop(1).map { |row| row.first(3) }).to eq([["https://example.com/post/found", "In the index", "Titled found"]])
  end

  it "queues a sync" do
    expect { post sync_seznam_url_statuses_path }.to change(SyncRequest, :count).by(1)

    expect(Seznam::SyncJob).to have_been_enqueued.with(only: ["url_statuses"], request_id: SyncRequest.latest("seznam_url_statuses").id.to_s)
  end
end
