# encoding: UTF-8

require "rails_helper"

RSpec.describe "Google sync and export requests", type: :request do
  it "lists a ranged sync with its days, and a batch with its size" do
    SyncRequest.create!(
      kind: "search_console_performance",
      trigger: "rake",
      status: "succeeded",
      from_date: Date.new(2026, 10, 1),
      to_date: Date.new(2026, 10, 7)
    )
    SyncRequest.create!(kind: "url_inspections", limit: 100)

    get sync_requests_path

    rows = Nokogiri::HTML5(response.body).css("tbody tr").map { it.text.squish }
    expect(rows.find { it.include?("Google search performance") }).to include("Search Console", "1 Oct, 2026 – 7 Oct, 2026 (7 days)")
    expect(rows.find { it.include?("Google URL inspection") }).to include("Next 100 pages")
  end

  it "shows the last sync on every Google page a sync can be started from" do
    SyncRequest.create!(kind: "search_console_performance", status: "running")

    [google_search_console_performance_breakdown_path("pages"), google_search_console_sitemaps_path,
      google_search_console_url_inspections_path, google_recaptcha_scores_path].each do |path|
      get path
      expect(Nokogiri::HTML5(response.body).at_css("#last-sync")).to be_present, "no last sync on #{path}"
    end
    get google_search_console_performance_breakdown_path("pages")
    expect(Nokogiri::HTML5(response.body).at_css("#last-sync").text).to include("Sync in progress")
  end

  it "records a report's export with its breakdown and period" do
    get google_search_console_performance_breakdown_path("queries", format: :csv, export: "daily", from: "2026-10-01", to: "2026-10-07")

    expect(ExportRequest.find_by(section: "Search performance")).to have_attributes(
      detail: "Queries, day by day, 1 Oct, 2026 – 7 Oct, 2026",
      filename: "search-console-queries-daily-2026-10-01-to-2026-10-07.csv"
    )
  end
end
