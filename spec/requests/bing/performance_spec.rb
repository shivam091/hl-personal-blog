# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing search performance", type: :request do
  let(:day) { Date.current - 3 }

  before do
    Bing::Stat.create!(report: "site", date: day, clicks: 7, impressions: 120)
    Bing::Stat.create!(
      report: "page",
      date: day,
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      clicks: 3,
      impressions: 40,
      position: 6.5
    )
    Bing::Stat.create!(
      report: "query",
      date: day,
      query: "flexbox gap",
      clicks: 1,
      impressions: 30,
      position: 9
    )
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

  it "spreads the queries' impressions over their average positions, on the Queries tab only" do
    Bing::Stat.create!(
      report: "query",
      date: day,
      query: "css grid",
      impressions: 12,
      position: 14
    )

    get bing_performance_breakdown_path("queries")

    tips = Nokogiri::HTML5(response.body).css("section[aria-labelledby=position-spread] [data-tip]").map do |bar|
      JSON.parse(bar["data-tip"])
    end
    expect(tips.to_h { |tip| [tip["title"], tip["rows"].first["value"]] }).to include("4–10" => "30", "11–20" => "12")

    get bing_performance_breakdown_path("pages")

    expect(response.body).not_to include("position-spread")
  end

  it "pairs the top queries with their pages, searchable by both" do
    Bing::QueryPageStat.create!(
      date: day,
      query: "svg icons",
      page: "https://blog.example.com/posts/svg",
      page_path: "/posts/svg",
      clicks: 2,
      impressions: 9
    )
    Bing::QueryPageStat.create!(
      date: day,
      query: "css subgrid",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      impressions: 4
    )

    get bing_performance_breakdown_path("query-pages", path: "svg", query: "svg")

    expect(response.body).to include("svg icons", "https://blog.example.com/posts/svg", "top 10 queries and 10 pages")
    expect(response.body).not_to include("css subgrid")
  end

  it "sends a search by page and query together to the queries split by page" do
    get bing_performance_breakdown_path("pages", path: "grid", query: "grid")

    page = Nokogiri::HTML5(response.body)
    expect(page.text).to include("Bing gives pages and queries together only for its top ones. Open Queries + pages, or remove one search.")
    expect(page.css("a").find { |link| link.text == "Queries + pages" }["href"]).to eq(bing_performance_breakdown_path("query-pages", path: "grid", query: "grid"))
  end

  it "offers the queries' split under their column rather than as a tab" do
    Bing::QueryPageStat.create!(
      date: day,
      query: "flexbox gap",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      impressions: 4
    )

    {"queries" => "No split", "query-pages" => "By page"}.each do |breakdown, picked|
      get bing_performance_breakdown_path(breakdown)

      page = Nokogiri::HTML5(response.body)
      expect(page.css("nav[aria-label=Breakdown] a").map do |tab|
        tab.text.squish
      end).to eq(%w[Pages Queries Countries Devices Days])
      expect(page.at_css("nav[aria-label=Breakdown] a[aria-current]").text.squish).to eq("Queries")
      split = page.at_css("thead select#breakdown-split")
      expect(split.css("option").map(&:text)).to eq(["No split", "By page"])
      expect(split.at_css("option[selected]").text).to eq(picked)
    end
  end

  it "shows the top queries' search volume and daily traffic on the Queries tab only" do
    Bing::KeywordStat.create!(
      date: Date.new(2026, 12, 7),
      query: "flexbox gap",
      impressions: 100,
      broad_impressions: 800
    )
    Bing::KeywordStat.create!(
      date: Date.new(2026, 12, 14),
      query: "flexbox gap",
      impressions: 60,
      broad_impressions: 500
    )
    Bing::QueryTrafficStat.create!(
      date: day,
      query: "flexbox gap",
      clicks: 1,
      impressions: 4
    )
    Bing::QueryTrafficStat.create!(
      date: day - 1,
      query: "flexbox gap",
      clicks: 0,
      impressions: 3
    )

    get bing_performance_breakdown_path("queries")

    cells = ->(id) {
      Nokogiri::HTML5(response.body).css("section[aria-labelledby=#{id}] tbody tr").map do |row|
        row.css("td").map { |cell| cell.text.squish }
      end
    }
    expect(cells.("keyword-volume")).to eq([["flexbox gap", "60", "500", "80"]])
    expect(cells.("query-traffic").first.first(3)).to eq(["flexbox gap", "1", "7"])

    get bing_performance_breakdown_path("pages")

    expect(response.body).not_to include("keyword-volume")
  end

  describe "charts" do
    let(:readouts) do
      lambda do |scope|
        Nokogiri::HTML5(response.body).css("#{scope} figure [data-tip]").map do |hit|
          JSON.parse(hit["data-tip"])["rows"].map do |row|
            row.values_at("name", "period", "value")
          end
        end
      end
    end

    before { Bing::Stat.delete_all }

    def weekly(date, impressions)
      Bing::Stat.create!(
        report: "page",
        date: Date.parse(date),
        page: "https://blog.example.com/posts/grid",
        page_path: "/posts/grid",
        impressions: impressions
      )
    end

    it "draws a week's pages under the week they cover, never by day" do
      weekly("2026-12-04", 5)
      weekly("2026-12-18", 8)

      get bing_performance_breakdown_path("pages", from: "2026-11-29", to: "2026-12-26", trend: "impressions", trend_by: "day")

      expect(readouts.("section[aria-label='Figures over time']")).to eq([
        [["Impressions", "27 Nov – 3 Dec, 2026", "5"]],
        [["Impressions", "4 Dec – 10 Dec, 2026", "No data"]],
        [["Impressions", "11 Dec – 17 Dec, 2026", "8"]],
        [["Impressions", "18 Dec – 24 Dec, 2026", "No data"]]
      ])
      expect(Nokogiri::HTML5(response.body).at_css("select#trend-by")).to be_nil
    end

    it "sets a week against the one it's compared with, on a period starting on a Friday" do
      weekly("2026-12-04", 5)
      weekly("2026-12-11", 8)

      get bing_performance_breakdown_path("pages", from: "2026-12-11", to: "2026-12-17", compare: "previous", trend: "impressions")

      expect(readouts.("section[aria-label='Figures over time']")).to eq([
        [["Impressions", "4 Dec – 10 Dec, 2026", "8"], ["Impressions", "27 Nov – 3 Dec, 2026", "5"]]
      ])
    end

    it "counts a week in the month it ended, and offers no days" do
      weekly("2026-12-04", 5)
      weekly("2026-11-01".to_date.next_occurring(:friday).iso8601, 3)

      get bing_performance_breakdown_path("pages", from: "2026-10-01", to: "2026-12-26", trend: "impressions", trend_by: "month", compare: "off")

      expect(readouts.("section[aria-label='Figures over time']").map do |rows|
        rows.first.last(2)
      end).to eq([["Nov – Dec, 2026", "3"], ["Dec, 2026 – Jan, 2027", "5"]])
      expect(Nokogiri::HTML5(response.body).css("select#trend-by option").map(&:text)).to eq(%w[Week Month])
    end

    it "says why a period no week is dated in has nothing to chart" do
      get bing_performance_breakdown_path("pages", from: "2026-12-14", to: "2026-12-16")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("none is dated in this period")
    end

    it "charts the top queries by day, a day Bing left one out as none only where it had the site's own figures" do
      Bing::Stat.create!(
        report: "site",
        date: Date.new(2026, 12, 11),
        impressions: 3
      )
      Bing::QueryTrafficStat.create!(
        date: Date.new(2026, 12, 10),
        query: "css grid",
        clicks: 1,
        impressions: 4
      )
      Bing::QueryTrafficStat.create!(
        date: Date.new(2026, 12, 13),
        query: "css grid",
        clicks: 0,
        impressions: 2
      )

      get bing_performance_breakdown_path("queries", from: "2026-12-10", to: "2026-12-14")

      impressions, clicks = readouts.("section[aria-labelledby=query-days]").each_slice(5).to_a
      expect(impressions.map { |rows| rows.first.last }).to eq(["4", "0", "No data", "2", "No data"])
      expect(clicks.map { |rows| rows.first.last }).to eq(["1", "0", "No data", "0", "No data"])
    end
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
    get bing_performance_breakdown_path("hours")

    expect(response).to have_http_status(:not_found)
  end
end
