# encoding: UTF-8

require "rails_helper"

RSpec.describe "Topic gaps report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "says so until Search Console has synced" do
    get reports_topic_gaps_path

    expect(response).to have_http_status(:ok)
    expect(page.at_css("#search-gaps").parent.text).to include("No Search Console figures yet.")
  end

  it "groups searches no entry answers by topic" do
    # The site's are its countries' added up: 108 elsewhere and 12 in India.
    search_console_row(date: Date.new(2026, 10, 5), impressions: 120, clicks: 1, position: 9.0)
    search_console_row(date: Date.new(2026, 10, 5), query: "rust lifetimes", impressions: 108, clicks: 1, position: 9.0)
    Google::SearchConsole::QueryCountryStat.create!(
      date: Date.new(2026, 10, 5),
      query: "rust lifetimes",
      country: "IN",
      impressions: 12,
      position: 9.0
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-10-05 10:00"),
      pages: ["/search"],
      events: Array.new(4) do
        {
          name: "search_no_results",
          path: "/search",
          props: {"search_term" => "WebGL "}
        }
      end
    )

    get reports_topic_gaps_path

    expect(page.css("#search-gaps ~ div tbody tr").map { |row| row.text.squish }).to eq(["rust · 1 query 120", "rust lifetimes No entry covers it 120 1 9.0"])
    expect(page.css("#site-search-gaps ~ div tbody td").map do |cell|
      cell.text.squish
    end).to eq(%w[webgl 4 4 1])

    get reports_topic_gaps_path(country: "IN", min_impressions: "50")
    expect(page.at_css("#search-gaps").parent.text).to include("Every query seen this often")
    expect(page.at_css("select[name=country] option[selected]").text).to include("IN")
  end

  it "sets each query against the period before, and leaves the changes out with the comparison off" do
    # Synced before the days compared with, which is what lets the change be trusted.
    search_console_row(date: Date.new(2026, 8, 1), impressions: 5, clicks: 0, position: 20.0)
    search_console_row(date: Date.new(2026, 8, 1), query: "unrelated", impressions: 5, clicks: 0, position: 20.0)
    search_console_row(date: Date.new(2026, 9, 1), query: "rust lifetimes", impressions: 60, clicks: 1, position: 12.0)
    search_console_row(date: Date.new(2026, 10, 5), query: "rust lifetimes", impressions: 120, clicks: 1, position: 9.0)

    get reports_topic_gaps_path

    expect(page.at_css("#period-compare")).to be_present
    expect(page.css("#search-gaps ~ div tbody tr").last.text.squish).to include("120 (+100%)")

    get reports_topic_gaps_path(compare: "off")

    expect(page.css("#search-gaps ~ div tbody tr").last.text).not_to include("(+")
  end

  it "shows another engine's gaps when picked, keeping it in the links and leaving out the country" do
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 10, 5),
      query: "rust lifetimes",
      impressions: 70
    )

    get reports_topic_gaps_path(engine: "yandex", country: "IN")

    expect(page.css("#search-gaps ~ div tbody tr").last.text.squish).to include("rust lifetimes No entry covers it 70")
    expect(page.at_css("nav[aria-label='Search engine'] a[aria-current]").text).to eq("Yandex")
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("engine=yandex")
    expect(page.at_css("select[name=country]")).to be_nil

    get reports_topic_gaps_path(engine: "yandex", format: :csv)
    expect(CSV.parse(response.body).second[1]).to eq("rust lifetimes")
  end

  it "puts every engine's searches together when picked, saying which showed each" do
    # The site's own row is what says Google has synced.
    search_console_row(date: Date.new(2026, 10, 5), impressions: 6, clicks: 1, position: 9.0)
    search_console_row(date: Date.new(2026, 10, 5), query: "rust lifetimes", impressions: 6, clicks: 1, position: 9.0)
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 10, 5),
      query: "Rust lifetimes",
      impressions: 7
    )

    get reports_topic_gaps_path(engine: "all")

    expect(page.at_css("nav[aria-label='Search engine'] a[aria-current]").text).to eq("All engines")
    expect(page.css("#search-gaps ~ div tbody tr").last.text.squish).to eq("rust lifetimes No entry covers it 13 1 Yandex: 7 Google: 6 at 9.0")

    get reports_topic_gaps_path(engine: "all", format: :csv)
    expect(CSV.parse(response.body).second.last).to eq("Yandex: 7; Google: 6")
  end

  it "exports the site searches that found nothing from their own link" do
    mixpanel_visit(
      at: Time.zone.parse("2026-10-05 10:00"),
      pages: ["/search"],
      events: Array.new(4) do
        {
          name: "search_no_results",
          path: "/search",
          props: {"search_term" => "webgl"}
        }
      end
    )

    get reports_topic_gaps_path(engine: "yandex")
    get page.at_css("a[href*='export=site-search']")["href"]

    rows = CSV.parse(response.body)
    expect(rows.first.first).to eq("Search term")
    expect(rows.drop(1).map(&:first)).to eq(["webgl"])
    expect(ExportRequest.last.filename).to start_with("topic-gaps-site-search-")
  end

  it "exports the gaps as CSV" do
    search_console_row(date: Date.new(2026, 10, 5), query: "rust lifetimes", impressions: 120, clicks: 1, position: 9.0)

    get reports_topic_gaps_path(format: :csv)

    expect(CSV.parse(response.body).second.first(4)).to eq(["rust", "rust lifetimes", "1", "120"])
  end
end
