# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex URL status", type: :request do
  def status(path, **attributes)
    page = SitemapPage.create!(
      url: "https://example.com/post/#{path}",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    Yandex::UrlStatus.create!(
      sitemap_page: page,
      url: page.url,
      fetched_at: 1.hour.ago,
      **attributes
    )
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

  it "says when Yandex isn't ready, and not once it is" do
    site = Yandex::SiteStatus.create!(
      data_status: "NOT_LOADED",
      checked_at: 1.hour.ago
    )
    get yandex_url_statuses_path
    expect(CGI.unescapeHTML(response.body)).to include("Yandex is still gathering the blog's data")

    site.update!(data_status: "OK", ready_at: Time.current)
    get yandex_url_statuses_path
    expect(response.body).not_to include("still gathering")
  end

  it "shows the HTTP status once, in its own column" do
    status("broken", state: "crawled", http_status: 404)

    get yandex_url_statuses_path(q: "broken")

    cells = Nokogiri::HTML5(response.body).css("tbody tr td").map do |cell|
      cell.text.strip
    end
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

  it "charts the states and why pages are excluded, each leading to its pages" do
    status("silent", state: "excluded")

    get yandex_url_statuses_path

    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("section[aria-labelledby=states] li a")["href"]).to eq(yandex_url_statuses_path(state: "excluded"))
    reasons = page.at_css("section[aria-labelledby=exclusions]")
    expect(reasons.text).to include("Low quality", "BRAND_NEW_CODE", "No reason given")
    expect(reasons.css("li a").map { |link| link["href"] }).to eq([yandex_url_statuses_path(reason: "LOW_QUALITY", state: "excluded")])
  end

  it "charts nothing before the first sync" do
    Yandex::UrlStatus.delete_all

    get yandex_url_statuses_path

    expect(Nokogiri::HTML5(response.body).at_css("#states, #exclusions")).to be_nil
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
