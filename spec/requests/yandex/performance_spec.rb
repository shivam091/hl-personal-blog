# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex search performance", type: :request do
  let(:day) { Date.current - 3 }

  before do
    Yandex::Stat.create!(report: "site", date: day, clicks: 7, impressions: 120, position: 8.2)
    Yandex::Stat.create!(report: "page", date: day, page: "https://blog.example.com/posts/grid", page_path: "/posts/grid",
      clicks: 3, impressions: 40, position: 6.5)
    Yandex::Stat.create!(report: "query", date: day, query: "flexbox gap", clicks: 1, impressions: 30, position: 9, demand: 640)
  end

  it "lists pages by default, with their totals" do
    get yandex_performance_path

    expect(response.body).to include("https://blog.example.com/posts/grid", "6.5")
    expect(response.body).not_to include("flexbox gap")
  end

  it "lists queries with their demand, each searchable on Yandex" do
    get yandex_performance_breakdown_path("queries", trend: "clicks,demand")

    expect(response.body).to include("flexbox gap", "640", "https://yandex.com/search/?text=flexbox+gap")
  end

  it "lists the site's days" do
    get yandex_performance_breakdown_path("days")

    expect(response.body).to include("120")
  end

  it "splits by device and country, and pairs queries with pages searchable by both" do
    Yandex::Stat.create!(report: "device", date: day, device: "Tablet", impressions: 77)
    Yandex::Stat.create!(report: "country", date: day, country: "KZ", page: "https://blog.example.com/posts/grid", page_path: "/posts/grid", impressions: 55)
    Yandex::Stat.create!(report: "query_page", date: day, query: "grid areas", page: "https://blog.example.com/posts/grid", page_path: "/posts/grid", impressions: 5)

    get yandex_performance_breakdown_path("devices")
    expect(response.body).to include("Tablet", "77")

    get yandex_performance_breakdown_path("countries", path: "grid")
    expect(response.body).to include("KZ", "55")

    get yandex_performance_breakdown_path("query_pages", path: "grid", query: "areas")
    expect(response.body).to include("grid areas")
  end

  it "explains a search the breakdown can't answer" do
    get yandex_performance_breakdown_path("days", path: "grid")
    expect(CGI.unescapeHTML(response.body)).to include("Days can't be searched by page. Open Pages, or remove the search.")

    get yandex_performance_breakdown_path("pages", path: "grid", query: "grid")
    expect(CGI.unescapeHTML(response.body)).to include("Open Query pages, or remove the search.")
  end

  it "exports a breakdown's totals" do
    get yandex_performance_breakdown_path("queries", format: :csv)

    expect(CSV.parse(response.body).first).to eq(["Query", "Clicks", "Impressions", "CTR", "Average position", "Demand"])
  end

  it "queues a sync" do
    expect { post yandex_performance_sync_path("queries") }.to change(SyncRequest, :count).by(1)

    expect(Yandex::SyncJob).to have_been_enqueued.with(only: ["performance"], request_id: SyncRequest.latest("yandex_performance").id.to_s)
    expect(response).to redirect_to(yandex_performance_breakdown_path("queries"))
  end

  it "404s an unknown breakdown" do
    get yandex_performance_breakdown_path("appearances")

    expect(response).to have_http_status(:not_found)
  end
end
