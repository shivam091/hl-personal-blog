# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::Insights do
  around { |example| travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run } }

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
end
