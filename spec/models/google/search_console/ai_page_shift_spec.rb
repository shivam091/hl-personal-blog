# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::AiPageShift do
  let(:rows) { Google::SearchConsole::GenerativeAiRow }

  def upload(from, to, pages)
    pages.each do |path, impressions|
      rows.create!(search_type: "Web", from: Date.parse(from), to: Date.parse(to), breakdown: "pages",
        label: "https://example.com#{path}", impressions: impressions)
    end
  end

  def shift(upload = nil)
    uploads = rows.uploads("Web")
    described_class.new(uploads, upload || uploads.first)
  end

  it "has nothing to compare until an earlier upload is kept" do
    upload("2026-10-01", "2026-10-30", "/a" => 30)

    expect(shift.any?).to be(false)
    expect([shift.entered, shift.dropped, shift.risers, shift.fallers]).to all(be_empty)
  end

  it "lists pages that came, went, rose and fell, by impressions a day over each upload's own days" do
    # 10 days, then 30: a page with the same impressions a day in both hasn't moved.
    upload("2026-09-21", "2026-09-30", "/steady" => 10, "/gone" => 20, "/stray" => 3, "/up" => 10, "/down" => 30)
    upload("2026-10-02", "2026-10-31", "/steady" => 30, "/new" => 15, "/up" => 90, "/down" => 30, "/faint" => 9)

    expect(shift.earlier.to).to eq(Date.new(2026, 9, 30))
    expect(shift.days_apart).to eq(31)
    expect(shift.entered.map { |row| [row.path, row.now_per_day] }).to eq([["/new", 0.5]])
    expect(shift.dropped.map(&:path)).to eq(["/gone"])
    expect(shift.risers.map { |row| [row.path, row.before_per_day, row.now_per_day] }).to eq([["/up", 1.0, 3.0]])
    expect(shift.fallers.map { |row| [row.path, row.change] }).to eq([["/down", -2.0]])
  end

  # The upload just before covers nearly the same days, so shows next to no change.
  it "compares with an upload a month or more before, or the one just before when there's none" do
    upload("2026-09-01", "2026-09-30", "/a" => 30)
    upload("2026-10-14", "2026-10-28", "/a" => 30)
    upload("2026-10-16", "2026-10-30", "/a" => 30)

    expect(shift.earlier.to).to eq(Date.new(2026, 9, 30))
    expect(shift(rows.uploads("Web").second).earlier.to).to eq(Date.new(2026, 9, 30))
    expect(shift(rows.uploads("Web").last).any?).to be(false)

    rows.where(to: Date.new(2026, 9, 30)).delete_all
    expect(shift.earlier.to).to eq(Date.new(2026, 10, 28))
  end
end
