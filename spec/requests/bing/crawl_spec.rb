# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing crawl and indexing", type: :request do
  it "adds up the days' crawling but reads indexed pages off the latest day" do
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 20), crawled_pages: 56, crawl_errors: 1, in_index: 2, code_2xx: 3)
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 21), crawled_pages: 14, crawl_errors: 0, in_index: 3, code_2xx: 4)

    get bing_crawl_path

    tiles = Nokogiri::HTML5(response.body).css("section[aria-label^='Crawl and indexing'] dl > div").map { |tile| tile.at_css("dd").text.squish }
    expect(tiles).to eq(["70", "1", "3", "0"])
    responses = Nokogiri::HTML5(response.body).css("section[aria-labelledby=responses] dd").map { |dd| dd.text.squish }
    expect(responses.first).to eq("4")
  end

  it "says when nothing has been synced yet" do
    get bing_crawl_path

    expect(response.body).to include("No crawl figures yet")
  end

  it "exports the days, newest first, under the page's headings" do
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 20), crawled_pages: 56)
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 21), crawled_pages: 14)

    get bing_crawl_path(format: :csv)

    rows = CSV.parse(response.body)
    expect(rows.first.first(4)).to eq(["Date", "Crawl requests", "Crawl errors", "Indexed pages"])
    expect(rows.drop(1).map(&:first)).to eq(%w[2026-12-21 2026-12-20])
  end

  it "queues a sync" do
    expect { post sync_bing_crawl_path }.to change(SyncRequest, :count).by(1)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["crawl"], request_id: SyncRequest.find_by(kind: "bing_crawl").id.to_s)
    expect(response).to redirect_to(bing_crawl_path)
  end
end
