# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::Visits do
  let(:period) { Period.new({from: "2026-12-01", to: "2026-12-03"}) }
  let(:visits) { described_class.new(period) }

  def session(id, date:, **attributes)
    Mixpanel::Session.create!(_id: id, device_id: id, date: date, **attributes)
  end

  it "counts human visits from Bing search by day and by landing page, blank on days not synced" do
    Mixpanel::Event.create!(
      _id: "e1",
      name: "page_viewed",
      date: Date.new(2026, 12, 1),
      session_id: "a"
    )
    Mixpanel::Event.create!(
      _id: "e2",
      name: "page_viewed",
      date: Date.new(2026, 12, 2),
      session_id: "c"
    )
    session("a", date: Date.new(2026, 12, 1), search_engine: "bing", landing_path: "/post/a")
    session("b", date: Date.new(2026, 12, 1), search_engine: "bing", landing_path: "/post/a", bot: true)
    session("c", date: Date.new(2026, 12, 2), search_engine: "google", landing_path: "/post/a")

    expect(visits.daily).to eq([1, 0, nil])
    expect(visits.total).to eq(1)
    expect(visits.by_page).to eq("/post/a" => 1)
  end
end
