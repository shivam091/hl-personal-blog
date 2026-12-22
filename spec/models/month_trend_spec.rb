# encoding: UTF-8

require "rails_helper"

RSpec.describe MonthTrend do
  subject(:trend) { described_class.new(
    to: Date.new(2026, 9, 30),
    today: Date.new(2026, 10, 12)
  ) }

  before do
    PageView.collection.insert_one(
      "_id" => "/post/a",
      "slug" => "/post/a",
      "countriesByDay" => {
        "2026-09-10" => {"IN" => 30},
        "2026-08-10" => {"IN" => 10}
      }
    )
    Bing::Stat.create!(
      report: "site",
      date: Date.new(2026, 9, 4),
      clicks: 2,
      impressions: 7
    )
  end

  it "adds each month up, leaving out an engine never synced and months before one was" do
    expect(trend.months).to eq([6, 7, 8, 9].map do |month|
      Date.new(2026, month, 1)
    end)
    expect(trend.readers.first.values).to eq([0, 0, 10, 30])
    expect(trend.clicks.map { |measure| [measure.label, measure.values] }).to eq([["Bing clicks", [nil, nil, nil, 2]]])
    expect(CSV.parse(trend.to_csv).last).to eq(["2026-09", "30", nil, "2", "7"])
  end

  it "reaches back a year and the same month before it, and no further" do
    later = described_class.new(
      to: Date.new(2028, 3, 14),
      today: Date.new(2028, 3, 15)
    )

    expect(later.months.first).to eq(Date.new(2027, 3, 1))
    expect(later.months.size).to eq(13)
    expect(later).to be_unfinished
    expect(later).not_to be_estimated
  end

  it "has nothing to show for the first month alone" do
    expect(described_class.new(
      to: Date.new(2026, 6, 30),
      today: Date.new(2026, 10, 12)
    ).any?).to be(false)
  end
end
