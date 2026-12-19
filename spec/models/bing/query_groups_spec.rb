# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::QueryGroups do
  let(:period) { Period.new({from: "2026-12-09", to: "2026-12-13"}) }

  before do
    Bing::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 11),
      query: "harshal ladhe blog",
      clicks: 2,
      impressions: 10,
      position: 1.0
    )
    Bing::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 11),
      query: "how to fix cors error",
      clicks: 3,
      impressions: 40,
      position: 6.0
    )
  end

  it "groups Bing's queries as Search Console's are" do
    groups = described_class.new(period)

    expect(groups.brand_split.map { |group| [group.name, group.clicks] }).to eq([["Branded", 2], ["Non-branded", 3]])
    expect(groups.intent_split.find { |group| group.name == "Troubleshooting" }.queries).to eq(1)
  end

  it "puts a week's clicks on the day the week is dated, blank on the days between" do
    daily = described_class.new(period).daily_brand(:clicks)

    expect(daily["Branded"]).to eq([nil, nil, 2, nil, nil])
    expect(daily["Non-branded"]).to eq([nil, nil, 3, nil, nil])
  end
end
