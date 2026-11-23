# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing query details", type: :request do
  let(:page) { Nokogiri::HTML5(response.body) }

  def rows(id)
    page.css("section[aria-labelledby=#{id}] tbody tr").map { |row| row.css("td").map { |cell| cell.text.squish } }
  end

  it "totals each query's traffic and pages, beside its search volume on Bing" do
    Bing::QueryTrafficStat.create!(date: Date.new(2026, 12, 20), query: "svg icons", clicks: 1, impressions: 4)
    Bing::QueryTrafficStat.create!(date: Date.new(2026, 12, 21), query: "svg icons", clicks: 0, impressions: 3)
    Bing::QueryPageStat.create!(date: Date.new(2026, 12, 14), query: "svg icons", page: "https://example.com/svg", impressions: 5)
    Bing::QueryPageStat.create!(date: Date.new(2026, 12, 7), query: "svg icons", page: "https://example.com/svg", impressions: 2)
    Bing::KeywordStat.create!(date: Date.new(2026, 12, 7), query: "svg icons", impressions: 100, broad_impressions: 800)
    Bing::KeywordStat.create!(date: Date.new(2026, 12, 14), query: "svg icons", impressions: 60, broad_impressions: 500)

    get bing_queries_path

    expect(rows("query-traffic").first.first(3)).to eq(["svg icons", "1", "7"])
    expect(rows("query-pages")).to eq([["svg icons", "https://example.com/svg", "0", "7"]])
    expect(rows("keyword-volume")).to eq([["svg icons", "60", "500", "80"]])
  end

  it "asks for search performance first when there are no queries to ask about" do
    get bing_queries_path

    expect(response.body).to include("Sync search performance first")
  end

  it "queues the query details and keyword volume together" do
    expect { post sync_bing_queries_path }.to change(SyncRequest, :count).by(2)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["query_details"], request_id: SyncRequest.find_by(kind: "bing_query_details").id.to_s)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["keywords"], request_id: SyncRequest.find_by(kind: "bing_keywords").id.to_s)
    expect(response).to redirect_to(bing_queries_path)
  end
end
