# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex search performance", type: :request do
  let(:day) { Date.current - 3 }

  before do
    Yandex::Stat.create!(
      report: "site",
      date: day,
      clicks: 7,
      impressions: 120,
      position: 8.2
    )
    Yandex::Stat.create!(
      report: "page",
      date: day,
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      clicks: 3,
      impressions: 40,
      position: 6.5
    )
    Yandex::Stat.create!(
      report: "query",
      date: day,
      query: "flexbox gap",
      clicks: 1,
      impressions: 30,
      position: 9,
      demand: 640
    )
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

  it "sends every figure along as data, so ticking one needs no request, while the page shows only those ticked" do
    get yandex_performance_breakdown_path("queries", trend: "clicks")

    page = Nokogiri::HTML5(response.body)
    figures = ->(markup) {
      markup.css("[data-figure]").map { |mark| mark["data-figure"] }.uniq
    }
    full = page.css("script[data-trend-full]").to_h do |script|
      [script["data-trend-full"], JSON.parse(script.text)]
    end
    every = %w[clicks impressions ctr position demand]

    expect(page.css("[data-trend-region]").to_h do |region|
      [region["data-trend-region"], figures.(region)]
    end)
      .to eq("chart" => %w[clicks], "filter" => %w[clicks], "table" => %w[clicks])
    expect(full.transform_values do |part|
      figures.(Nokogiri::HTML5.fragment(part["html"]))
    end)
      .to match("chart" => match_array(every), "filter" => every, "table" => every)
    expect(full["chart"]["axes"].keys).to eq(every)
  end

  it "lists the site's days" do
    get yandex_performance_breakdown_path("days")

    expect(response.body).to include("120")
  end

  it "says the days are added up while Yandex isn't ready" do
    Yandex::SiteStatus.create!(
      data_status: "NOT_LOADED",
      checked_at: 1.hour.ago
    )

    get yandex_performance_breakdown_path("days")
    expect(CGI.unescapeHTML(response.body)).to include("its pages' figures added up")

    get yandex_performance_breakdown_path("pages")
    expect(response.body).not_to include("figures added up")
  end

  it "splits by device and country, and pairs queries with pages searchable by both" do
    Yandex::Stat.create!(
      report: "device",
      date: day,
      device: "Tablet",
      impressions: 77
    )
    Yandex::Stat.create!(
      report: "country",
      date: day,
      country: "KZ",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      impressions: 55
    )
    Yandex::Stat.create!(
      report: "query_page",
      date: day,
      query: "grid areas",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      impressions: 5
    )

    get yandex_performance_breakdown_path("devices")
    expect(response.body).to include("Tablet", "77")

    get yandex_performance_breakdown_path("countries", path: "grid")
    expect(response.body).to include("KZ", "55")

    get yandex_performance_breakdown_path("query-pages", path: "grid", query: "areas")
    expect(response.body).to include("grid areas")
  end

  it "charts queries by position, countries on a map and devices as shares, each on its own tab" do
    Yandex::Stat.create!(
      report: "device",
      date: day,
      device: "Tablet",
      clicks: 2,
      impressions: 77
    )
    Yandex::Stat.create!(
      report: "country",
      date: day,
      country: "IN",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      clicks: 2,
      impressions: 55
    )
    cards = %w[position-spread countries-map breakdown-shares]

    {
      "queries" => ["position-spread", "30"],
      "countries" => ["countries-map", "55"],
      "devices" => ["breakdown-shares", "77"],
      "days" => nil
    }.each do |breakdown, (card, figure)|
      get yandex_performance_breakdown_path(breakdown)

      page = Nokogiri::HTML5(response.body)
      expect(cards.select { |id| page.at_css("section[aria-labelledby=#{id}]") }).to eq([card].compact)
      expect(page.css("section[aria-labelledby=#{card}] [data-tip]").map do |mark|
        mark["data-tip"]
      end.join).to include(figure) if card
    end
  end

  it "explains a search the breakdown can't answer" do
    get yandex_performance_breakdown_path("days", path: "grid")
    expect(Nokogiri::HTML5(response.body).text).to include("Days can't be searched by page. Open Pages, or remove the search.")

    get yandex_performance_breakdown_path("pages", path: "grid", query: "grid")
    page = Nokogiri::HTML5(response.body)
    expect(page.text).to include("Open Queries + pages, or remove the search.")
    expect(page.css("a").find { |link| link.text == "Queries + pages" }["href"]).to eq(yandex_performance_breakdown_path("query-pages", path: "grid", query: "grid"))
  end

  it "offers the queries' split under their column rather than as a tab" do
    Yandex::Stat.create!(
      report: "query_page",
      date: day,
      query: "flexbox gap",
      page: "https://blog.example.com/posts/grid",
      page_path: "/posts/grid",
      impressions: 5
    )

    {"queries" => "No split", "query-pages" => "By page"}.each do |breakdown, picked|
      get yandex_performance_breakdown_path(breakdown)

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

  it "charts a synced day a breakdown has no rows for as zero, and one not synced as a gap" do
    Yandex::Stat.create!(
      report: "site",
      date: day + 1,
      clicks: 0,
      impressions: 0
    )

    get yandex_performance_breakdown_path("queries", trend: "impressions", trend_by: "day", from: day.iso8601, to: (day + 2).iso8601)

    readouts = Nokogiri::HTML5(response.body).at_css("figure").css("[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])["rows"].first["value"]
    end
    expect(readouts).to eq(["30", "0", "No data"])
  end

  it "joins the average position faintly across days with no impressions and days not synced" do
    [1, 2].each do |after|
      Yandex::Stat.create!(
        report: "site",
        date: day + after,
        impressions: after - 1
      )
    end
    Yandex::Stat.create!(
      report: "query",
      date: day + 2,
      query: "flexbox gap",
      impressions: 1,
      position: 3
    )
    chart = lambda do
      get yandex_performance_breakdown_path("queries", trend: "position", trend_by: "day", from: day.iso8601, to: (day + 2).iso8601)
      Nokogiri::HTML5(response.body).at_css("figure")
    end

    shown = chart.call
    expect(shown.css("polyline[data-join]").size).to eq(1)
    expect(shown.css("[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])["rows"].first["value"]
    end).to eq(["9.0", "Not shown", "3.0"])

    Yandex::Stat.where(report: "site", date: day + 1).delete_all
    unsynced = chart.call
    expect(unsynced.css("polyline[data-join]").size).to eq(1)
    expect(unsynced.css("[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])["rows"].first["value"]
    end).to eq(["9.0", "No data", "3.0"])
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
