# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Report do
  let(:period) { Period.new(
    {from: "2026-10-01", to: "2026-10-11"},
    today: Date.new(2026, 10, 12)
  ) }
  let(:day) { Time.zone.parse("2026-10-10 18:00") }

  subject(:report) { described_class.new(period) }

  it "buckets each entry view by the reading its page leaves add up to, leaving out other pages and misclicks" do
    mixpanel_visit(at: day, pages: [
      {path: "/post/a", group: "post", seconds: 45},
      {path: "/tutorial/b", group: "tutorial", seconds: 200}
    ])
    mixpanel_visit(at: day + 1.hour, pages: [
      {path: "/post/a", group: "post", seconds: 2},
      {path: "/about", group: "page", seconds: 90}
    ])

    expect(report.dwell_buckets).to eq([["<10s", 0], ["10-30s", 0], ["30-60s", 1], ["60-180s", 0], ["180s+", 1]])
  end
end
