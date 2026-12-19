# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::QueryGroups do
  let(:groups) {
    described_class.new(Period.new({from: "2026-12-09", to: "2026-12-13"}))
  }

  before do
    (9..12).each do |day|
      Yandex::Stat.create!(
        report: "site",
        date: Date.new(2026, 12, day),
        clicks: 5,
        impressions: 60
      )
    end
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 11),
      query: "harshal ladhe blog",
      clicks: 2,
      impressions: 10,
      position: 1.0
    )
    Yandex::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 11),
      query: "how to fix cors error",
      clicks: 3,
      impressions: 40,
      position: 6.0
    )
  end

  it "groups Yandex's queries as Search Console's are" do
    expect(groups.brand_split.map { |group| [group.name, group.clicks] }).to eq([["Branded", 2], ["Non-branded", 3]])
    expect(groups.intent_split.find { |group| group.name == "Troubleshooting" }.queries).to eq(1)
  end

  it "leaves days from before the queries, and days not synced, blank rather than without clicks" do
    expect(groups.daily_brand(:clicks)["Branded"]).to eq([nil, nil, 2, 0, nil])
  end
end
