# encoding: UTF-8

require "rails_helper"

RSpec.describe AiPageFigures do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  let(:period) { Period.new({}) }
  let(:figures) do
    described_class.new(
      google: Google::SearchConsole::GenerativeAiSummary.new(period),
      bing: Bing::AiSearch.new(period)
    )
  end

  def google_page(path, clicks: nil)
    Google::SearchConsole::GenerativeAiStat.find_or_create_by!(
      search_type: "Web",
      date: Date.new(2026, 12, 1)
    )
    Google::SearchConsole::GenerativeAiRow.create!(
      search_type: "Web",
      from: Date.new(2026, 12, 1),
      to: Date.new(2026, 12, 14),
      breakdown: "pages",
      label: "https://blog.example.com#{path}",
      impressions: 5,
      clicks: clicks
    )
  end

  it "has no column for an engine with nothing uploaded" do
    expect(figures).not_to be_any
    expect([figures.csv_headings, figures.totals("/a")]).to eq([[], []])
  end

  it "gives each engine's figures a column, adding up the pages asked for" do
    google_page("/a", clicks: 1)
    google_page("/b", clicks: 0)
    Bing::AiCitation.record("pages", [{label: "https://blog.example.com/a", citations: 3}])

    expect(figures.columns.map(&:label)).to eq(["Google AI impressions", "Google AI clicks", "Bing AI citations"])
    expect(figures.totals(%w[/a /b])).to eq([10, 1, 3])
    expect(figures.totals("/unseen")).to eq([0, 0, 0])
    expect(figures.csv_headings.last).to eq("Bing AI citations uploaded 2026-12-19")
  end

  it "leaves clicks unknown from an export made before Google counted them" do
    google_page("/a")

    expect(figures.totals("/a")).to eq([5, nil])
  end
end
