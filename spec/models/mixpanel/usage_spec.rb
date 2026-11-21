# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Usage do
  let(:today) { Date.new(2026, 11, 10) }

  def usage(**options)
    described_class.new(today: today, credentials: {}, **options)
  end

  def stored_event(id, date, replay_id: nil)
    Mixpanel::Event.create!(
      _id: id,
      name: "page_viewed",
      date: date,
      time: date.to_time,
      replay_id: replay_id
    )
  end

  it "counts each day's whole export and projects the month at its pace" do
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 11, 1),
      events: 400_000,
      kept: 300_000,
      replay_ids: %w[a b]
    )
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 11, 2),
      events: 200_000,
      kept: 150_000,
      replay_ids: %w[b c]
    )
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 10, 31),
      events: 999,
      replay_ids: %w[z]
    )

    expect(usage.events).to have_attributes(used: 600_000, limit: 1_000_000)
    expect(usage.replays).to have_attributes(used: 3, limit: 10_000)
    expect(usage.synced_through).to eq(Date.new(2026, 11, 2))
    expect(usage.projected_events).to eq(9_000_000)
    expect(usage).to be_over_by_month_end
    expect(usage).not_to be_estimated
  end

  it "falls back on the events stored for a day synced before its export was counted, and says the month reads low" do
    stored_event("a", Date.new(2026, 11, 3), replay_id: "rep")
    stored_event("b", Date.new(2026, 11, 3))

    expect(usage.events.used).to eq(2)
    expect(usage.replays.used).to eq(1)
    expect(usage).to be_estimated
  end

  it "doesn't count an event again under the day it fell on here when its UTC day was counted" do
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 11, 3),
      events: 5,
      kept: 1
    )
    Mixpanel::Event.create!(
      _id: "a",
      name: "page_viewed",
      date: Date.new(2026, 11, 4),
      time: Time.zone.parse("2026-11-04 02:00")
    )

    expect(usage.events.used).to eq(5)
    expect(usage).not_to be_estimated
  end

  it "takes the plan's allowances from credentials" do
    plan = described_class.new(
      today: today,
      credentials: {monthly_events: 20_000_000, monthly_replays: "5000"}
    )

    expect(plan.events.limit).to eq(20_000_000)
    expect(plan.replays.limit).to eq(5000)
  end

  it "lists the names behind the month's volume, most first, marking Mixpanel's own" do
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 11, 1),
      event_counts: [
        {"name" => "page_viewed", "count" => 5},
        {"name" => "$identify", "count" => 2}
      ]
    )
    Mixpanel::DailyVolume.create!(
      _id: Date.new(2026, 11, 2),
      event_counts: [{"name" => "$identify", "count" => 4}]
    )

    expect(usage.top_events).to eq([["$identify", 6, false], ["page_viewed", 5, true]])
  end

  it "reads a past month as it closed, without a way forward past this one" do
    past = usage(month: described_class.parse_month("2026-10"))

    expect(past.month).to eq(Date.new(2026, 10, 1))
    expect(past.next_month).to eq(Date.new(2026, 11, 1))
    expect(usage.next_month).to be_nil
    expect(described_class.parse_month("2026-13")).to be_nil
  end
end
