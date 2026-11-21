# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Explore do
  let(:today) { Date.new(2026, 10, 12) }
  let(:period) { Period.new(
    {from: "2026-10-05", to: "2026-10-11"},
    today: today
  ) }
  let(:monday) { Time.zone.parse("2026-10-05 10:00") }

  def explore(key, of: period)
    described_class.new(
      Mixpanel::Report.new(of),
      described_class::BREAKDOWNS.fetch(key)
    )
  end

  def plotting(**params)
    BreakdownChart::Plotting.read(params, width: 1, period: period)
  end

  context "with a returning desktop reader and a mobile one" do
    before do
      mixpanel_visit(at: monday, device_id: "a", device: "desktop", pages: ["/", "/about"])
      mixpanel_visit(at: monday + 2.days, device_id: "a", device: "desktop", pages: ["/"])
      mixpanel_visit(at: monday + 2.days, device_id: "b", device: "mobile", pages: ["/"])
    end

    it "ranks devices by views, with each one's visitors, first visits and engagement" do
      devices = explore("device")

      expect(devices.rows.map(&:values)).to eq([["desktop"], ["mobile"]])
      expect(devices.row(["desktop"]).figures).to include(
        views: 3,
        visitors: 1,
        views_per_visitor: 3.0,
        new_visitors: 1,
        sessions: 2,
        engaged_sessions: 1,
        engagement_rate: 0.5
      )
      expect(devices.totals).to include(views: 4, visitors: 2, new_visitors: 2, sessions: 3)
      expect(devices.chart_metric.label).to eq("Views")
    end

    it "tells a device's first visit from its returns" do
      types = explore("visitor-type")

      expect(types.rows.map do |row|
        [row.values, row.figures[:views], row.figures[:sessions]]
      end).to eq([[["new"], 3, 2], [["returning"], 1, 1]])
    end

    it "charts the leading rows a day at a time, leaving days not synced as gaps" do
      chart = explore("device").chart(plotting)

      expect(chart.dates).to eq((Date.new(2026, 10, 5)..Date.new(2026, 10, 11)).to_a)
      expect(chart.total).to eq([2, nil, 2, nil, nil, nil, nil])
      expect(chart.rows.map { |row| [row.label, row.value, row.daily] }).to eq([
        ["desktop", 3, [2, nil, 1, nil, nil, nil, nil]],
        ["mobile", 1, [0, nil, 1, nil, nil, nil, nil]]
      ])
      expect(chart.previous_name).to be_nil
    end

    it "charts only the ticked rows, skipping one the period lacks, and none once every tick is cleared" do
      devices = explore("device")

      expect(devices.chart(plotting(plot: [["mobile"], ["tablet"]].to_json)).rows.map(&:values)).to eq([["mobile"]])
      expect(devices.chart(plotting(plot: "[]")).rows).to be_empty
      expect(plotting(plot_total: "0").total).to be(false)
    end
  end

  it "reads each row against the period before, cut to this period's length" do
    mixpanel_visit(at: Time.zone.parse("2026-09-29 10:00"), device: "desktop", pages: ["/", "/a"])
    mixpanel_visit(at: monday, device: "desktop", pages: ["/"])

    chart = explore("device").chart(plotting)

    expect(chart.previous_name).to eq(period.previous.to_s)
    expect(chart.previous_total).to eq([nil, 2, nil, nil, nil, nil, nil])
    expect(chart.rows.map { |row| [row.previous_value, row.previous_daily] }).to eq([[2, [nil, 2, nil, nil, nil, nil, nil]]])
  end

  it "sums days into Monday weeks, leaving a week with nothing synced blank" do
    fortnight = Period.new(
      {from: "2026-10-05", to: "2026-10-18"},
      today: Date.new(2026, 10, 19)
    )

    expect(explore("device", of: fortnight).bucketed([1] * 7 + [nil] * 7, fortnight, "week")).to eq([7, nil])
  end

  it "counts page views by path, with entrances and the reading of the views that were read" do
    mixpanel_visit(at: monday, pages: [
      {path: "/post/a", title: "A", seconds: 40, scroll: 50},
      {path: "/post/b"}
    ])
    mixpanel_visit(at: monday + 1.hour, pages: [
      {path: "/post/a", title: "A", seconds: 20, scroll: 10}
    ])

    paths = explore("page-path")
    expect(paths.rows.map(&:values)).to eq([["/post/a"], ["/post/b"]])
    expect(paths.row(["/post/a"]).figures).to include(views: 2, visitors: 2, sessions: 2, entrances: 2, seconds_per_view: 30.0)
    expect(paths.row(["/post/b"]).figures).to include(views: 1, entrances: 0, seconds_per_view: nil)

    titles = explore("page-title")
    expect(titles.rows.map(&:values)).to eq([["A"], [nil]])
    expect(titles.label([nil])).to eq("(none)")
  end

  it "counts events by name, with the sessions and visitors that sent them" do
    mixpanel_visit(at: monday, pages: ["/post/a"], events: [
      {name: "share", path: "/post/a"}
    ])
    mixpanel_visit(at: monday, pages: ["/post/a"])

    events = explore("event")
    expect(events.chart_metric.label).to eq("Event count")
    expect(events.row(["page_viewed"]).figures).to eq(event_count: 2, sessions: 2, visitors: 2, events_per_session: 1.0)
    expect(events.row(["share"]).figures).to eq(event_count: 1, sessions: 1, visitors: 1, events_per_session: 1.0)
    expect(events.totals[:event_count]).to eq(5)
  end

  it "puts a returning visitor's sessions under the channel of their first visit, even one before the period" do
    mixpanel_visit(at: Time.zone.parse("2026-09-20 10:00"), device_id: "r", pages: ["/"], source: "social", referring_domain: "www.reddit.com")
    mixpanel_visit(at: monday, device_id: "r", pages: ["/"], source: "direct")
    mixpanel_visit(at: monday, device_id: "n", pages: ["/"], source: "search", referring_domain: "www.google.com")

    channels = explore("channel")
    expect(channels.chart_metric.label).to eq("New visitors")
    expect(channels.rows.map do |row|
      [row.values, row.figures[:sessions], row.figures[:new_visitors]]
    end).to eq([
      [["search", "google.com", nil], 1, 1],
      [["social", "reddit.com", nil], 1, 0]
    ])
  end

  it "exports every row under the total, a missing value named" do
    mixpanel_visit(at: monday, device: nil, pages: ["/"])

    csv = CSV.parse(explore("device").to_csv)
    expect(csv.first).to eq(["Device", "Views", "Visitors", "Views per visitor", "New visitors", "Sessions", "Engaged sessions", "Engagement rate"])
    expect(csv.drop(1).map(&:first)).to eq(["Total", "(none)"])
  end
end
