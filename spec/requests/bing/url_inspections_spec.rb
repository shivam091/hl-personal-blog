# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing URL inspection", type: :request do
  let(:crawled) { SitemapPage.create!(
    url: "https://example.com/post/crawled",
    last_modified_at: Time.utc(2026, 12, 1)
  ) }
  let(:missing) { SitemapPage.create!(
    url: "https://example.com/post/missing",
    last_modified_at: Time.utc(2026, 12, 1)
  ) }

  before do
    Bing::UrlInfo.create!(
      sitemap_page: crawled,
      url: crawled.url,
      http_status: 200,
      last_crawled_at: Time.utc(2026, 12, 5),
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: missing,
      url: missing.url,
      http_status: 404,
      fetched_at: 1.day.ago
    )
    SitemapPage.create!(
      url: "https://example.com/post/unchecked",
      last_modified_at: Time.utc(2026, 12, 2)
    )
  end

  it "lists what Bing knows, filterable by state, and the pages not checked yet" do
    get bing_url_inspections_path

    expect(response.body).to include("/post/crawled", "/post/missing", "Not checked yet (1)", "/post/unchecked")

    get bing_url_inspections_path(state: "failed")
    expect(response.body).to include("/post/missing")
    expect(response.body).not_to include("/post/crawled")
  end

  it "counts a page Bing gave a crawl date but no HTTP code as crawled, even if a later check was refused" do
    quiet = SitemapPage.create!(
      url: "https://example.com/post/quiet",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    retried = SitemapPage.create!(
      url: "https://example.com/post/retried",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    refused = SitemapPage.create!(
      url: "https://example.com/post/refused",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    Bing::UrlInfo.create!(
      sitemap_page: quiet,
      url: quiet.url,
      last_crawled_at: Time.utc(2026, 12, 17),
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: retried,
      url: retried.url,
      last_crawled_at: Time.utc(2026, 12, 17),
      error: "UnknownError (HTTP 400)",
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: refused,
      url: refused.url,
      error: "UnknownError (HTTP 400)",
      fetched_at: 1.day.ago
    )

    get bing_url_inspections_path(state: "crawled")
    expect(response.body).to include("/post/crawled", "/post/quiet", "/post/retried")
    expect(response.body).not_to include("/post/refused")

    get bing_url_inspections_path(state: "refused")
    expect(response.body).to include("/post/refused")
    expect(response.body).not_to include("/post/retried")
  end

  it "charts the pages by state, each leading to its pages with the search kept" do
    get bing_url_inspections_path(q: "post")

    card = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=states]")
    expect(card.css("li a").map(&:text)).to contain_exactly("Crawled", "Error")
    expect(card.at_css("li a:contains('Error')")["href"]).to eq(bing_url_inspections_path(q: "post", state: "failed"))
  end

  it "charts no states when nothing matches" do
    get bing_url_inspections_path(q: "nowhere")

    expect(Nokogiri::HTML5(response.body).at_css("#states")).to be_nil
  end

  it "charts how long new entries took to be discovered" do
    published = Time.zone.local(2026, 12, 10, 9)
    FeedEntry.create!(
      url: crawled.url,
      name: "Crawled",
      type: "post",
      published_at: published,
      last_modified_at: published
    )
    Bing::UrlInfo.find_by(url: crawled.url).update!(discovered_at: published + 3.days)

    get bing_url_inspections_path

    expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=discovery-delays]").text.squish).to include("Half were discovered within 3 days")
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
    expect(Bing::SyncJob).to have_been_enqueued.with(
      only: ["url_inspections"],
      limit: Bing::UrlInfoSyncService::DEFAULT_LIMIT,
      request_id: request.id.to_s
    )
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
