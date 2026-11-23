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

  it "explains a search the breakdown can't answer" do
    get bing_performance_breakdown_path("days", path: "grid")

    expect(response.body).to include("Bing keeps pages apart from the other figures. Open Pages, or remove the search.")
  end

  it "exports a breakdown's totals" do
    get bing_performance_breakdown_path("queries", format: :csv)

    expect(CSV.parse(response.body).first).to eq(["Query", "Clicks", "Impressions", "CTR", "Average position"])
    expect(response.body).to include("flexbox gap")
  end

  it "queues a sync with no range of days" do
    expect { post bing_performance_sync_path("pages") }.to change(SyncRequest, :count).by(1)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["performance"], request_id: SyncRequest.find_by(kind: "bing_performance").id.to_s)
    expect(response).to redirect_to(bing_performance_breakdown_path("pages"))
  end

  it "404s an unknown breakdown" do
    get bing_performance_breakdown_path("countries")

    expect(response).to have_http_status(:not_found)
  end
end
