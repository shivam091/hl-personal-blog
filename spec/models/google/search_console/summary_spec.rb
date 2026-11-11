# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::Summary do
  let(:period) { Period.new(
    {from: "2026-10-06", to: "2026-10-12"},
    today: Date.new(2026, 10, 12)
  ) }

  def stat(model = Google::SearchConsole::Stat, **attributes)
    search_console_row(model, search_type: "web", **attributes)
  end

  before do
    stat(date: Date.new(2026, 10, 7), clicks: 10, impressions: 400, position: 8.0)
    stat(date: Date.new(2026, 10, 8), clicks: 30, impressions: 600, position: 6.0)
    stat(date: Date.new(2026, 9, 29), clicks: 5, impressions: 100, position: 12.0)
    stat(Google::SearchConsole::CountryStat, date: Date.new(2026, 10, 7), country: "IN", clicks: 7, impressions: 200, position: 5.0)
    stat(date: Date.new(2026, 10, 7), search_type: "image", clicks: 99, impressions: 999, position: 1.0)
    stat(date: Date.new(2026, 10, 7), query: "css grid", clicks: 20, impressions: 500, position: 7.0)
    stat(date: Date.new(2026, 9, 29), query: "css grid", clicks: 2, impressions: 300, position: 11.0)
    stat(date: Date.new(2026, 10, 8), query: "git rebase", clicks: 9, impressions: 40, position: 2.0)
    stat(date: Date.new(2026, 10, 8), query: "rare", clicks: 0, impressions: 60, position: 30.0)
    stat(date: Date.new(2026, 10, 7), page: "https://blog.example.com/post/a", page_path: "/post/a", clicks: 1, impressions: 300, position: 9.0)
    stat(date: Date.new(2026, 10, 7), page: "https://blog.example.com/post/b", page_path: "/post/b", clicks: 30, impressions: 300, position: 3.0)
    stat(
      date: Date.new(2026, 10, 7),
      page: "https://blog.example.com/post/a",
      page_path: "/post/a",
      query: "css grid",
      clicks: 1,
      impressions: 250,
      position: 9.0
    )
  end

  subject(:summary) { described_class.new(period) }

  it "fills every day of the period, leaving unsynced ones blank" do
    expect(summary.daily(:clicks)).to eq([nil, 109, 30, nil, nil, nil, nil])
  end

  it "lists a page's own queries and totals" do
    expect(summary.page_queries("/post/a").map { |row| row[:query] }).to eq(["css grid"])
    expect(summary.page_totals("/post/a").impressions).to eq(300)
  end
end
