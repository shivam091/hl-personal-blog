# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::IssueClearance do
  def rage(path) = {
    name: "$mp_rage_click",
    path: path,
    props: {"element" => "button"}
  }

  def dead(path) = {
    name: "$mp_dead_click",
    path: path,
    props: {"element" => "a"}
  }

  it "starts on the last full quarter" do
    travel_to(Time.zone.local(2026, 12, 11, 12)) do
      expect(described_class.new(kind: "rage_click")).to have_attributes(from: Date.new(2026, 7, 1), to: Date.new(2026, 9, 30))
    end
  end

  it "clears one kind in the range and recounts the sessions it was in" do
    inside = mixpanel_visit(at: Time.zone.parse("2026-08-10 10:00"), pages: ["/a"], events: [rage("/a"), dead("/a")])
    outside = mixpanel_visit(at: Time.zone.parse("2026-10-01 10:00"), pages: ["/a"], events: [rage("/a")])
    clearance = described_class.new(
      kind: "rage_click",
      from: "2026-07-01",
      to: "2026-09-30"
    )

    expect(clearance.clear).to eq(1)

    expect(Mixpanel::Event.where(name: "$mp_rage_click").pluck(:session_id)).to eq([outside])
    expect(Mixpanel::Event.where(name: "$mp_dead_click").count).to eq(1)
    expect(Mixpanel::Session.find(inside)).to have_attributes(rage_clicks: 0, dead_clicks: 1)
    expect(Mixpanel::Session.find(outside).rage_clicks).to eq(1)
  end

  it "rejects an unknown kind, a range that ends before it starts, or a mistyped date" do
    expect(described_class.new(kind: "page_viewed")).not_to be_valid
    backwards = described_class.new(
      kind: "js_error",
      from: "2026-10-05",
      to: "2026-10-01"
    )
    mistyped = described_class.new(kind: "js_error", from: "2026-13-40", to: "")

    expect(backwards).not_to be_valid
    expect(backwards.errors[:to]).to eq(["can't be before the start date"])
    expect(mistyped).not_to be_valid
    expect(mistyped.errors[:from]).to eq(["is not a valid date"])
    expect(mistyped.errors[:to]).to eq(["can't be blank"])
  end
end
