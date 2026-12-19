# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Summary do
  let(:period) { Period.new(
    {from: "2026-11-29", to: "2026-11-30"},
    today: Date.new(2026, 12, 1)
  ) }

  before do
    events = [
      mixpanel_event("page_viewed", time: Time.zone.parse("2026-11-30 10:00"), current_page_title: "Grid"),
      mixpanel_event("page_leave", time: Time.zone.parse("2026-11-30 10:01"), view_id: "v", path: "/post/css/grid", engaged_seconds: 30),
      mixpanel_event("page_viewed", time: Time.zone.parse("2026-11-30 11:00"), session_id: "s-2", "$device_id" => "dev-2", mp_country_code: "US"),
      mixpanel_event("page_viewed", time: Time.zone.parse("2026-11-30 12:00"), session_id: "s-3", "$device_id" => "bot", "$actor_type" => "bot")
    ]
    mixpanel_stubs.get("/api/2.0/export") do
      [200, {}, mixpanel_export(*events)]
    end
    Mixpanel::SyncService.call(days: 1, to: Date.new(2026, 11, 30), client: mixpanel_client)
  end

  it "counts readers' page views by day, leaving a day not synced blank, and by country" do
    summary = described_class.new(period)

    expect(summary.daily_views).to eq([nil, 2])
    expect(summary.views).to eq(2)
    expect(summary.countries).to eq("IN" => 1, "US" => 1)
    expect(described_class.new(period, country: "US").views).to eq(1)
  end

  it "reads a page's views, sessions and reading time" do
    totals = described_class.new(period).page_totals("post/css/grid")

    expect(totals).to have_attributes(views: 2, sessions: 2, engagement_seconds: 30, engaged_sessions: 1)
    expect(described_class.new(period).sessions.engagement_rate).to eq(0.5)
  end
end
