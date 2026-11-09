# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::HourClearance do
  def hour(date, at)
    Google::SearchConsole::HourStat.create!(
      search_type: "web",
      date: date,
      hour_at: at,
      clicks: 1
    )
  end

  it "starts on the last full quarter" do
    travel_to(Time.zone.local(2026, 12, 11, 12)) do
      expect(described_class.new).to have_attributes(from: Date.new(2026, 7, 1), to: Date.new(2026, 9, 30))
    end
    travel_to(Time.zone.local(2026, 2, 3, 12)) do
      expect(described_class.new).to have_attributes(from: Date.new(2025, 10, 1), to: Date.new(2025, 12, 31))
    end
  end

  it "clears whole Pacific days in the range, keeping the days either side" do
    # Late on the 1st Pacific is already the 2nd in UTC, so a cut by time
    # would keep part of that day.
    hour(Date.new(2026, 10, 1), Time.utc(2026, 10, 1, 7))
    hour(Date.new(2026, 10, 1), Time.utc(2026, 10, 2, 6))
    hour(Date.new(2026, 10, 2), Time.utc(2026, 10, 2, 20))
    kept = [hour(Date.new(2026, 9, 30), Time.utc(2026, 9, 30, 20)), hour(Date.new(2026, 10, 3), Time.utc(2026, 10, 3, 7))]
    clearance = described_class.new(from: "2026-10-01", to: "2026-10-02")

    expect(clearance.scope.count).to eq(3)
    clearance.clear

    expect(Google::SearchConsole::HourStat.all.to_a).to match_array(kept)
  end

  it "rejects a range that ends before it starts, or a mistyped date" do
    backwards = described_class.new(from: "2026-10-05", to: "2026-10-01")
    mistyped = described_class.new(from: "2026-13-40", to: "")

    expect(backwards).not_to be_valid
    expect(backwards.errors[:to]).to eq(["can't be before the start date"])
    expect(mistyped).not_to be_valid
    expect(mistyped.errors[:from]).to eq(["is not a valid date"])
    expect(mistyped.errors[:to]).to eq(["can't be blank"])
  end
end
