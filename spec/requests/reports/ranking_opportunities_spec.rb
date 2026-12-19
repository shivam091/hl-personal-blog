# encoding: UTF-8

require "rails_helper"

RSpec.describe "Ranking opportunities report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "says so before Search Console has synced" do
    get reports_ranking_opportunities_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No Search Console figures yet.")
  end

  it "lists striking-distance queries and pages losing clicks" do
    search_console_row(date: Date.new(2026, 8, 1), clicks: 1, impressions: 1)
    search_console_row(
      date: Date.new(2026, 10, 1),
      query: "css grid",
      position: 3.0,
      impressions: 200,
      clicks: 40
    )
    search_console_row(
      date: Date.new(2026, 10, 1),
      query: "subgrid",
      position: 8.0,
      impressions: 500,
      clicks: 5
    )
    search_console_row(
      date: Date.new(2026, 9, 1),
      page: "https://blog.example.com/post/grid",
      page_path: "/post/grid",
      clicks: 50,
      impressions: 1000,
      position: 3.0
    )

    get reports_ranking_opportunities_path

    cells = ->(id) {
      page.css("##{id} ~ div table tbody tr").map do |row|
        row.css("td").map { |td| td.text.squish }
      end
    }
    expect(cells.("striking-distance")).to eq([["subgrid", "—", "5", "500 (new)", "8.0 New", "1.0%", "+95"]])
    expect(cells.("losing-pages")).to eq([["/post/grid", "0", "−50", "0 (−100%)", "—", "—", "Fewer searches"]])
  end

  it "leaves out what losing pages are judged against, and every change, with No comparison" do
    search_console_row(date: Date.new(2026, 8, 1), clicks: 1, impressions: 1)
    search_console_row(date: Date.new(2026, 10, 1), query: "css grid", position: 3.0, impressions: 200, clicks: 40)
    search_console_row(date: Date.new(2026, 10, 1), query: "subgrid", position: 8.0, impressions: 500, clicks: 5)

    get reports_ranking_opportunities_path(compare: "off")

    cells = ->(id) {
      page.css("##{id} ~ div table tbody tr").map do |row|
        row.css("td").map { |td| td.text.squish }
      end
    }
    expect(cells.("striking-distance")).to eq([["subgrid", "—", "5", "500", "8.0", "1.0%", "+95"]])
    expect(page.at_css("#losing-pages").parent.text).to include("shows once a comparison is picked")
    expect(cells.("losing-pages")).to be_empty
  end

  it "shows another engine's queries when picked" do
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 10, 5),
      query: "css grid",
      impressions: 200,
      clicks: 40,
      position: 3.0
    )
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 10, 5),
      query: "subgrid",
      impressions: 500,
      clicks: 5,
      position: 8.0
    )
    Yandex::Stat.create!(
      report: "query_page",
      date: Date.new(2026, 10, 5),
      query: "subgrid",
      page_path: "/post/grid",
      impressions: 500
    )

    get reports_ranking_opportunities_path(engine: "yandex", country: "IN", compare: "off")

    expect(page.css("#striking-distance ~ div table tbody td").map do |td|
      td.text.squish
    end).to eq(["subgrid", "/post/grid", "5", "500", "8.0", "1.0%", "+95"])
    expect(page.at_css("a[href*='.csv']")["href"]).to include("engine=yandex")

    get reports_ranking_opportunities_path(engine: "bing")
    expect(page.text).to include("No Bing figures yet.")

    get reports_ranking_opportunities_path(engine: "yandex", format: :csv)
    expect(CSV.parse(response.body).second.first(2)).to eq(["subgrid", "/post/grid"])
  end

  it "lists every engine's rows together, each named and judged on its own engine's CTR" do
    search_console_row(date: Date.new(2026, 8, 1), clicks: 1, impressions: 1)
    search_console_row(date: Date.new(2026, 10, 1), query: "css grid", position: 3.0, impressions: 200, clicks: 40)
    search_console_row(date: Date.new(2026, 10, 1), query: "subgrid", position: 8.0, impressions: 500, clicks: 5)
    [["css grid", 3.0, 200, 100], ["subgrid", 8.0, 100, 0]].each do |query, position, impressions, clicks|
      Yandex::Stat.create!(
        report: "query",
        date: Date.new(2026, 10, 5),
        query: query,
        position: position,
        impressions: impressions,
        clicks: clicks
      )
    end

    get reports_ranking_opportunities_path(engine: "all", compare: "off")

    expect(page.css("#striking-distance ~ div table tbody tr").map do |row|
      row.css("td").map { |td| td.text.squish }
    end).to eq([
      ["Google", "subgrid", "—", "5", "500", "8.0", "1.0%", "+95"],
      ["Yandex", "subgrid", "—", "0", "100", "8.0", "0.0%", "+50"]
    ])

    get reports_ranking_opportunities_path(engine: "all", format: :csv)
    expect(CSV.parse(response.body, headers: true).map { |row| row["Engine"] }).to eq(%w[Google Yandex])
  end

  it "names the engines whose pages can't be judged, as they have nothing earlier" do
    search_console_row(date: Date.new(2026, 8, 1), clicks: 1, impressions: 1)
    Yandex::Stat.create!(
      report: "page",
      date: Date.new(2026, 10, 5),
      page_path: "/post/a",
      impressions: 9
    )

    get reports_ranking_opportunities_path(engine: "all")

    expect(page.at_css("#losing-pages").parent.text.squish).to include("Yandex figures don't reach back that far")
  end

  it "narrows queries to a country, leaving pages, which aren't split by country, every country's" do
    search_console_row(date: Date.new(2026, 10, 1), position: 8.0, impressions: 800, clicks: 8)
    search_console_row(date: Date.new(2026, 10, 1), query: "subgrid", position: 8.0, impressions: 500, clicks: 5)
    Google::SearchConsole::QueryCountryStat.create!(
      date: Date.new(2026, 10, 1),
      query: "grid gap",
      country: "IN",
      position: 9.0,
      impressions: 300,
      clicks: 3
    )

    get reports_ranking_opportunities_path(country: "IN")

    expect(page.css("#striking-distance ~ div table tbody td:first-child").map(&:text)).to eq(["grid gap"])
    expect(page.at_css("#losing-pages").parent.text).to include("Pages here cover every country")
    expect(page.at_css("a[href*='.csv'][href*='country=IN']")).to be_present

    get reports_ranking_opportunities_path(country: "IN", compare: "country", vs: "US")

    expect(page.at_css("#losing-pages").parent.text).to include("Pages here cover every country")
  end
end
