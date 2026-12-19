# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex insights report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "asks for a sync before there are figures" do
    get reports_yandex_insights_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No Yandex figures yet")
  end

  context "with figures" do
    before do
      day = Date.new(2026, 12, 11)
      Yandex::Stat.create!(
        report: "site",
        date: day,
        clicks: 12,
        impressions: 300,
        position: 8.0
      )
      Yandex::Stat.create!(
        report: "query",
        date: day,
        query: "css grid",
        clicks: 3,
        impressions: 80,
        position: 12.0,
        demand: 700
      )
      Yandex::Stat.create!(
        report: "query",
        date: day,
        query: "git rebase",
        clicks: 8,
        impressions: 60,
        position: 2.0,
        demand: 900
      )
      Yandex::Stat.create!(
        report: "page",
        date: day,
        page: "https://blog.example.com/post/a",
        page_path: "/post/a",
        clicks: 5,
        impressions: 50,
        position: 3.0
      )
      search_console_row(search_type: "web", date: day, clicks: 4, impressions: 100)
      search_console_row(search_type: "web", date: day, query: "git rebase", clicks: 1, impressions: 90, position: 15.0)
    end

    it "splits its clicks by country and device" do
      Yandex::Stat.create!(
        report: "country",
        date: Date.new(2026, 12, 11),
        country: "IN",
        page_path: "/post/a",
        clicks: 4,
        impressions: 9
      )
      Yandex::Stat.create!(
        report: "device",
        date: Date.new(2026, 12, 11),
        device: "Mobile",
        clicks: 7,
        impressions: 20
      )

      get reports_yandex_insights_path

      expect(page.at_css("section[aria-labelledby=search-countries]").text.squish).to include("IN 4 100% 9 100%", "can be lower than its totals")
      expect(page.at_css("section[aria-labelledby=search-devices]").text.squish).to include("Mobile 7 100% 20 100%")
    end

    it "shows what's searched for and ranked low, and sets Yandex beside Google" do
      get reports_yandex_insights_path

      expect(response).to have_http_status(:ok)
      expect(page.css("#top-queries ~ div tbody tr td:first-child").map(&:text)).to eq(["git rebase", "css grid"])
      demand = page.css("section[aria-labelledby=demand] tbody tr").map do |row|
        row.css("td").first(2).map { |cell| cell.text.squish }
      end
      expect(demand).to eq([["css grid", "700"]])
      expect(page.at_css("[aria-labelledby=engines]").text).to include("Yandex had 12 of the", "16 clicks")

      get reports_yandex_insights_path(share_figure: "impressions")
      expect(page.at_css("[aria-labelledby=engines]").text).to include("impressions the two engines counted")
      expect(page.at_css("#engines-panel-engine").text).to include("git rebase")
      expect(page.text).to include("Its pages and queries begin on")
    end

    it "exports what each card shows" do
      get reports_yandex_insights_path(format: :csv, export: "engines")

      expect(response.media_type).to eq("text/csv")
      expect(CSV.parse(response.body)[1]).to eq(["/post/a", "5", "0", "1.0", "50", "0", "3.0", nil])

      get reports_yandex_insights_path(format: :csv, export: "demand")

      expect(CSV.parse(response.body).last).to eq(["css grid", "700", "3", "80", "12.0"])
    end
  end
end
