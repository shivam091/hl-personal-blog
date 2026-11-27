# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing search performance", type: :request do
  let(:day) { Date.current - 3 }

  before do
    Bing::Stat.create!(report: "site", date: day, clicks: 7, impressions: 120)
    Bing::Stat.create!(report: "page", date: day, page: "https://blog.example.com/posts/grid", page_path: "/posts/grid",
      clicks: 3, impressions: 40, position: 6.5)
    Bing::Stat.create!(report: "query", date: day, query: "flexbox gap", clicks: 1, impressions: 30, position: 9)
  end

  it "lists pages by default, with their totals" do
    get bing_performance_path

    expect(response.body).to include("https://blog.example.com/posts/grid", "6.5")
    expect(response.body).not_to include("flexbox gap")
  end

  it "lists queries, each searchable on Bing" do
    get bing_performance_breakdown_path("queries")

    expect(response.body).to include("flexbox gap", "https://www.bing.com/search?q=flexbox+gap")
  end

  it "pairs the top queries with their pages, searchable by both" do
    Bing::QueryPageStat.create!(date: day, query: "svg icons", page: "https://blog.example.com/posts/svg", page_path: "/posts/svg", clicks: 2, impressions: 9)
    Bing::QueryPageStat.create!(date: day, query: "css subgrid", page: "https://blog.example.com/posts/grid", page_path: "/posts/grid", impressions: 4)

    get bing_performance_breakdown_path("query_pages", path: "svg", query: "svg")

    expect(response.body).to include("svg icons", "https://blog.example.com/posts/svg", "top 10 queries and 10 pages")
    expect(response.body).not_to include("css subgrid")
  end

  it "sends a search by page and query together to Query pages" do
    get bing_performance_breakdown_path("pages", path: "grid", query: "grid")

    expect(response.body).to include("Bing gives pages and queries together only for its top ones. Open Query pages, or remove one search.")
  end

  it "shows the top queries' search volume and daily traffic on the Queries tab only" do
    Bing::KeywordStat.create!(date: Date.new(2026, 12, 7), query: "flexbox gap", impressions: 100, broad_impressions: 800)
    Bing::KeywordStat.create!(date: Date.new(2026, 12, 14), query: "flexbox gap", impressions: 60, broad_impressions: 500)
    Bing::QueryTrafficStat.create!(date: day, query: "flexbox gap", clicks: 1, impressions: 4)
    Bing::QueryTrafficStat.create!(date: day - 1, query: "flexbox gap", clicks: 0, impressions: 3)

    get bing_performance_breakdown_path("queries")

    cells = ->(id) { Nokogiri::HTML5(response.body).css("section[aria-labelledby=#{id}] tbody tr").map { |row| row.css("td").map { |cell| cell.text.squish } } }
    expect(cells.("keyword-volume")).to eq([["flexbox gap", "60", "500", "80"]])
    expect(cells.("query-traffic").first.first(3)).to eq(["flexbox gap", "1", "7"])

    get bing_performance_breakdown_path("pages")

    expect(response.body).not_to include("keyword-volume")
  end

  it "leaves the cards out until there's anything to show" do
    get bing_performance_breakdown_path("queries")

    expect(response.body).not_to include("keyword-volume", "query-traffic")
  end

  it "explains a search the breakdown can't answer" do
    get bing_performance_breakdown_path("days", path: "grid")

    expect(response.body).to include("Bing keeps pages apart from the other figures. Open Pages, or remove the search.")
  end

  it "exports a breakdown's totals" do
    get bing_performance_breakdown_path("queries", format: :csv)

    expect(CSV.parse(response.body).first).to eq(["Query", "Clicks", "Impressions", "CTR", "Average position"])
    expect(response.body).to include("flexbox gap")
  end

  it "queues a sync with no range of days, with the query pages and search volume beside it" do
    expect { post bing_performance_sync_path("pages") }.to change(SyncRequest, :count).by(3)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["performance"], request_id: SyncRequest.find_by(kind: "bing_performance").id.to_s)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["query_details"], request_id: SyncRequest.find_by(kind: "bing_query_details").id.to_s)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["keywords"], request_id: SyncRequest.find_by(kind: "bing_keywords").id.to_s)
    expect(response).to redirect_to(bing_performance_breakdown_path("pages"))
  end

  it "404s an unknown breakdown" do
    get bing_performance_breakdown_path("countries")

    expect(response).to have_http_status(:not_found)
  end
end
