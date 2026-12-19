# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing insights report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "splits clicks by country and device from the last uploads, and says so until there are any" do
    Bing::Stat.create!(
      report: "site",
      date: Date.new(2026, 12, 11),
      clicks: 3,
      impressions: 9
    )

    get reports_bing_insights_path
    expect(page.at_css("section[aria-labelledby=search-countries]").text).to include("No countries uploaded yet")

    {"countries" => "IN", "devices" => "Mobile"}.each do |kind, label|
      Bing::BreakdownTotal.create!(
        kind: kind,
        label: label,
        clicks: 3,
        impressions: 9,
        exported_on: Date.new(2026, 12, 14),
        uploaded_at: Time.current
      )
    end

    get reports_bing_insights_path
    expect(page.at_css("section[aria-labelledby=search-countries]").text.squish).to include("IN 3 100% 9 100%", "14 Dec, 2026")
    expect(page.at_css("section[aria-labelledby=search-devices]").text.squish).to include("Mobile 3 100% 9 100%", "14 Dec, 2026")
  end

  it "asks for a sync before there are figures" do
    get reports_bing_insights_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No Bing figures yet")
  end

  context "with figures" do
    before do
      Bing::Stat.create!(
        report: "site",
        date: Date.new(2026, 12, 11),
        clicks: 12,
        impressions: 300
      )
      Bing::Stat.create!(
        report: "query",
        date: Date.new(2026, 12, 11),
        query: "css grid",
        clicks: 3,
        impressions: 80,
        position: 9.0
      )
      Bing::Stat.create!(
        report: "query",
        date: Date.new(2026, 12, 11),
        query: "git rebase",
        clicks: 8,
        impressions: 60,
        position: 2.0
      )
      search_console_row(search_type: "web", date: Date.new(2026, 12, 11), clicks: 4, impressions: 100)
      search_console_row(search_type: "web", date: Date.new(2026, 12, 11), query: "css grid", clicks: 1, impressions: 90, position: 15.0)
    end

    it "shows Bing's own cards and sets Bing beside Google" do
      get reports_bing_insights_path

      expect(response).to have_http_status(:ok)
      expect(page.css("#top-queries ~ div tbody tr td:first-child").map(&:text)).to eq(["git rebase", "css grid"])
      expect(page.css("#opportunities ~ div table tbody td:first-child").map(&:text)).to eq(["css grid"])
      expect(page.at_css("[aria-labelledby=engines]").text).to include("Bing had 12 of the", "16 clicks")
      expect(page.at_css("#engines-panel-engine").text).to include("css grid")
      expect(page.text).to include("No AI Performance uploads yet")
    end

    it "exports Bing and Google page by page, and Bing's queries" do
      Bing::Stat.create!(
        report: "page",
        date: Date.new(2026, 12, 11),
        page: "https://blog.example.com/post/a",
        page_path: "/post/a",
        clicks: 5,
        impressions: 50,
        position: 3.0
      )

      get reports_bing_insights_path(format: :csv, export: "engines")

      expect(response.media_type).to eq("text/csv")
      expect(CSV.parse(response.body)[1]).to eq(["/post/a", "5", "0", "1.0", "50", "0", "3.0", nil])

      get reports_bing_insights_path(format: :csv, export: "queries")

      expect(CSV.parse(response.body).drop(1).map(&:first)).to eq(["git rebase", "css grid"])
    end
  end

  it "offers the pages changed since Bing's last crawl to IndexNow" do
    Bing::Stat.create!(
      report: "site",
      date: Date.new(2026, 12, 11),
      clicks: 1,
      impressions: 10
    )
    changed = SitemapPage.create!(
      url: "https://blog.example.com/post/a",
      last_modified_at: Time.utc(2026, 12, 10)
    )
    Bing::UrlInfo.create!(
      sitemap_page: changed,
      url: changed.url,
      last_crawled_at: Time.utc(2026, 12, 1)
    )

    get reports_bing_insights_path

    form = page.at_css("form[action='#{submit_selected_bing_index_now_path}']")
    expect(form.css("input[name='ids[]']").map { |input| input["value"] }).to eq([changed.id.to_s])
  end
end
