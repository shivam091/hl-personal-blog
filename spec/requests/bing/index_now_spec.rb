# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing IndexNow", type: :request do
  def page
    Nokogiri::HTML5(response.body)
  end

  def live_url(row)
    row.at_css("a[title=\"Open in a new tab\"]")["href"]
  end

  let!(:waiting) { SitemapPage.create!(
    url: "https://harshal-ladhe.in/new",
    last_modified_at: 1.day.ago
  ) }
  let!(:accepted) do
    SitemapPage.create!(
      url: "https://harshal-ladhe.in/old",
      last_modified_at: 3.days.ago
    ).tap do |sitemap_page|
      Bing::IndexNowPage.create!(
        sitemap_page: sitemap_page,
        submitted_at: 2.days.ago
      )
    end
  end
  let!(:refused) do
    SitemapPage.create!(
      url: "https://harshal-ladhe.in/refused",
      last_modified_at: 3.days.ago
    ).tap do |sitemap_page|
      Bing::IndexNowPage.create!(
        sitemap_page: sitemap_page,
        status: 403,
        error: "HTTP 403"
      )
    end
  end

  it "lists each page with where it stands, and filters to the waiting ones" do
    get bing_index_now_path

    expect(response).to have_http_status(:ok)
    states = page.css("table tbody tr").to_h do |row|
      [live_url(row), row.css("td")[3].at_css("span").text]
    end
    expect(states).to eq(
      "https://harshal-ladhe.in/new" => "Not sent",
      "https://harshal-ladhe.in/old" => "Accepted",
      "https://harshal-ladhe.in/refused" => "Refused"
    )

    get bing_index_now_path(status: "waiting")

    expect(page.css("table tbody tr").map { live_url(it) }).to contain_exactly(waiting.url, refused.url)
  end

  it "links a page to its views only when it has some, and to Bing's index for each" do
    PageView.collection.insert_one("_id" => "/new", "slug" => "/new")

    get bing_index_now_path

    rows = page.css("table tbody tr").index_by { live_url(it) }
    expect(rows[waiting.url].at_css("a:not([target])")["href"]).to eq(page_view_path("/new"))
    expect(rows[accepted.url].at_css("a:not([target])")).to be_nil
    expect(rows[accepted.url].at_css("a[title=\"Check in Bing's index\"]")["href"])
      .to eq("https://www.bing.com/search?q=url%3Ahttps%3A%2F%2Fharshal-ladhe.in%2Fold")
  end

  it "queues the pages changed since a day, keeping the day on the sync request" do
    expect {
      post submit_bing_index_now_path, params: {
        index_now_submission: {
          pages: "since",
          since: 2.days.ago.to_date.iso8601
        }
      }
    }.to have_enqueued_job(IndexNowSubmitJob).with(hash_including(since: 2.days.ago.to_date.iso8601, every: false))

    expect(response).to redirect_to(bing_index_now_path)
    expect(flash[:notice]).to start_with("Sending 1 page to IndexNow")
    expect(SyncRequest.last).to have_attributes(kind: "index_now", from_date: 2.days.ago.to_date)
  end

  it "reopens the dialog when the day is missing" do
    post submit_bing_index_now_path, params: {
      index_now_submission: {pages: "since", since: ""}
    }

    expect(response).to have_http_status(:unprocessable_content)
    expect(page.at_css("[data-modal-open-value]")["data-modal-open-value"]).to eq("true")
  end

  it "queues the selected pages" do
    expect {
      post submit_selected_bing_index_now_path, params: {ids: [accepted.id.to_s]}
    }.to have_enqueued_job(IndexNowSubmitJob).with(hash_including(ids: [accepted.id.to_s]))
  end
end
