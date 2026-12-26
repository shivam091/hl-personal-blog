# encoding: UTF-8

require "rails_helper"

RSpec.describe MixpanelDaily do
  let(:period) { Period.new(
    {from: "2026-11-28", to: "2026-11-30"},
    today: Date.new(2026, 12, 1)
  ) }

  before do
    store_mixpanel(
      Date.new(2026, 11, 29) => [mixpanel_view(Date.new(2026, 11, 29), "/post/a", session: "s-1", device: "reader")],
      Date.new(2026, 11, 30) => [
        mixpanel_view(Date.new(2026, 11, 30), "/post/a", session: "s-2", device: "reader"),
        mixpanel_view(Date.new(2026, 11, 30), "/post/b", session: "s-3", device: "reader"),
        mixpanel_view(Date.new(2026, 11, 30), "/post/a", session: "s-4", device: "visitor", country: "US")
      ]
    )
  end

  it "counts sessions and visitors by day, leaving a day not synced blank" do
    daily = described_class.new(period)

    expect(daily.sessions).to eq([nil, 1, 3])
    expect(daily.visitors).to eq([nil, 1, 2])
  end

  it "narrows to a country" do
    expect(described_class.new(period, country: "US").sessions).to eq([nil, 0, 1])
  end
end
