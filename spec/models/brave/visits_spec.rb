# encoding: UTF-8

require "rails_helper"

RSpec.describe Brave::Visits do
  it "counts visits from Brave search and leaves its other sites out" do
    day = Date.new(2026, 12, 6)
    Mixpanel::Event.create!(_id: "e1", name: "page_viewed", date: day, session_id: "a")
    %w[search.brave.com community.brave.com brave.com www.google.com].each_with_index do |domain, index|
      Mixpanel::Session.create!(_id: index.to_s, device_id: index.to_s, date: day, referring_domain: domain, landing_path: "/post/a")
    end
    visits = described_class.new(Period.new({from: "2026-12-06", to: "2026-12-07"}))

    expect(visits.by_page).to eq("/post/a" => 1)
    expect(CSV.parse(visits.to_csv)).to eq([["Date", "Visits from Brave"], ["2026-12-06", "1"], ["2026-12-07", nil]])
  end
end
