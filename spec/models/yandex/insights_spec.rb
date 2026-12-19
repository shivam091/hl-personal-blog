# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::Insights do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  let(:period) { Period.new({from: "2026-12-12", to: "2026-12-18"}) }
  let(:insights) { described_class.new(period) }

  def stat(**attributes)
    Yandex::Stat.create!(**attributes)
  end

  it "takes the totals from the site's days, leaving days not synced blank" do
    stat(report: "site", date: Date.new(2026, 12, 13), clicks: 4, impressions: 30, position: 4.0)
    stat(report: "site", date: Date.new(2026, 12, 14), clicks: 1, impressions: 10, position: 8.0)
    stat(report: "query", date: Date.new(2026, 12, 13), query: "css grid", clicks: 9, impressions: 90, position: 1.0)

    expect(insights.totals).to have_attributes(clicks: 5, impressions: 40, position: 5.0)
    expect(insights.daily(:clicks)).to eq([nil, 4, 1, nil, nil, nil, nil])
  end

  it "compares the totals before the queries reach back far enough to be compared" do
    stat(report: "site", date: Date.new(2026, 12, 5), clicks: 3, impressions: 30)
    stat(report: "query", date: Date.new(2026, 12, 13), query: "css grid", clicks: 1, impressions: 10)

    expect(insights.previous_totals.clicks).to eq(3)
    expect(insights.previous_synced?).to be(false)
    expect(insights.new_queries).to be_empty
  end

  it "lists the most searched queries the blog ranks past the first page for" do
    day = Date.new(2026, 12, 13)
    stat(report: "query", date: day, query: "css grid", impressions: 3, position: 14.0, demand: 900)
    stat(report: "query", date: day, query: "flexbox", impressions: 9, position: 25.0, demand: 4000)
    stat(report: "query", date: day, query: "git rebase", impressions: 9, position: 3.0, demand: 9000)
    stat(report: "query", date: day, query: "svg icons", impressions: 9, position: 30.0)

    expect(insights.unmet_demand.map { |row| row[:query] }).to eq(["flexbox", "css grid"])
  end

  it "names the day the pages and queries begin only when the period starts before it" do
    expect(insights.details_start).to be_nil

    stat(report: "query", date: Date.new(2026, 12, 13), query: "css grid", impressions: 1)

    expect(described_class.new(period).details_start).to eq(Date.new(2026, 12, 13))
    expect(described_class.new(Period.new({from: "2026-12-13", to: "2026-12-18"})).details_start).to be_nil
  end

  it "adds a country up from its pages, and says which countries it knows nothing of" do
    stat(report: "site", date: Date.new(2026, 12, 15), clicks: 9, impressions: 90)
    stat(report: "country", date: Date.new(2026, 12, 13), country: "IN", page_path: "/a", clicks: 1, impressions: 10)
    stat(report: "country", date: Date.new(2026, 12, 13), country: "IN", page_path: "/b", clicks: 2, impressions: 10)
    stat(report: "country", date: Date.new(2026, 12, 13), country: "US", page_path: "/a", clicks: 4, impressions: 10)
    india = described_class.new(period, country: "IN")

    expect(india.totals.clicks).to eq(3)
    expect(india.daily(:clicks)).to eq([nil, 3, nil, 0, nil, nil, nil])
    expect(described_class.new(period, country: CountryCodes::Except.new("IN")).totals.clicks).to eq(4)
    expect(insights.splits?("IN")).to be(true)
    expect(insights.splits?("FR")).to be(false)
  end

  it "draws a page by day from when its pages begin, not the site's earlier days" do
    (12..15).each do |day|
      stat(report: "site", date: Date.new(2026, 12, day), impressions: 9)
    end
    stat(report: "page", date: Date.new(2026, 12, 13), page_path: "/b", impressions: 5)
    stat(report: "page", date: Date.new(2026, 12, 14), page_path: "/a", clicks: 2, impressions: 5, position: 4.0)

    expect(insights.page_daily("/a")).to eq(
      clicks: [nil, 0, 2, 0, nil, nil, nil],
      impressions: [nil, 0, 5, 0, nil, nil, nil],
      position: [nil, nil, 4.0, nil, nil, nil, nil]
    )
  end
end
