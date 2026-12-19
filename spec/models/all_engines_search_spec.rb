# encoding: UTF-8

require "rails_helper"

RSpec.describe AllEnginesSearch do
  let(:period) { Period.new(
    {from: "2026-10-01", to: "2026-10-12"},
    today: Date.new(2026, 10, 13)
  ) }
  let(:date) { Date.new(2026, 10, 5) }

  subject(:search) do
    described_class.new(
      period,
      engines: [Google::SearchConsole::Summary, Bing::Insights, Yandex::Insights].map do |summary|
        summary.new(period)
      end
    )
  end

  it "adds up a query the engines saw, whatever its case, and takes the page from the one that showed it most" do
    search_console_row(date: date, query: "css grid", impressions: 6, clicks: 1, position: 8.0)
    search_console_row(date: date, query: "css grid", page: "https://blog.example.com/", page_path: "/", impressions: 6, clicks: 1, position: 8.0)
    Yandex::Stat.create!(
      report: "query",
      date: date,
      query: "CSS Grid",
      impressions: 9,
      clicks: 2,
      position: 3.0
    )
    Yandex::Stat.create!(
      report: "query_page",
      date: date,
      query: "CSS Grid",
      page_path: "/post/css-grid",
      impressions: 9
    )

    expect(search.queries.map do |row|
      [row.query, row.impressions, row.clicks, row.by_engine.keys]
    end).to eq([["css grid", 15, 3, %w[Google Yandex]]])
    expect(search.ranking_pages(["css grid"])).to eq("css grid" => "/post/css-grid")
    expect(TopicGaps.new(period, engine: search).gaps.map do |gap|
      [gap.query, gap.seen_on.map(&:first)]
    end).to eq([["css grid", %w[Yandex Google]]])
  end

  it "says nothing ranks for a query only where every engine showing it names its pages" do
    search_console_row(date: date, impressions: 20)
    search_console_row(date: date, query: "rust", impressions: 20)
    Bing::Stat.create!(
      report: "query",
      date: date,
      query: "webgl",
      impressions: 20
    )

    expect(search.names_every_ranking_page?("rust")).to be(true)
    expect(search.names_every_ranking_page?("webgl")).to be(false)
  end

  it "has nothing before any engine synced" do
    expect(search.any?).to be(false)
    expect(search.compared?).to be(false)
  end
end
