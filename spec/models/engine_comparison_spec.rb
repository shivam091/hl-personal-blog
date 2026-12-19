# encoding: UTF-8

require "rails_helper"

RSpec.describe EngineComparison do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  let(:period) { Period.new({from: "2026-12-07", to: "2026-12-18"}) }
  let(:comparison) do
    described_class.new(
      period,
      engine: Bing::Insights.new(period),
      google: Google::SearchConsole::Summary.new(period)
    )
  end

  def bing(**attributes)
    Bing::Stat.create!(**{date: Date.new(2026, 12, 11)}.merge(attributes))
  end

  def google(**attributes)
    search_console_row(**{search_type: "web", date: Date.new(2026, 12, 11)}.merge(attributes))
  end

  it "joins queries whatever their case and says which engine ranks each clearly higher" do
    bing(report: "query", query: "CSS Grid", clicks: 4, impressions: 40, position: 2.0)
    google(query: "css grid", clicks: 1, impressions: 50, position: 9.0)
    bing(report: "query", query: "git rebase", clicks: 0, impressions: 20, position: 6.0)
    google(query: "git rebase", clicks: 5, impressions: 60, position: 5.0)

    rows = comparison.queries.index_by(&:key)

    expect(rows.keys).to contain_exactly("CSS Grid", "git rebase")
    expect(rows["CSS Grid"]).to have_attributes(engine_clicks: 4, google_clicks: 1, engine_share: 0.8, leader: :engine)
    expect(rows["git rebase"].leader).to be_nil
    expect(comparison.leaders(:engine).map(&:key)).to eq(["CSS Grid"])
    expect(comparison.leaders(:google)).to be_empty
  end

  it "works out the engine's share of each bucket from its sums, leaving out days either engine lacks" do
    bing(report: "site", date: Date.new(2026, 12, 8), clicks: 3, impressions: 30)
    google(date: Date.new(2026, 12, 8), clicks: 1, impressions: 10)
    bing(report: "site", date: Date.new(2026, 12, 9), clicks: 1, impressions: 10)
    google(date: Date.new(2026, 12, 9), clicks: 3, impressions: 30)
    bing(report: "site", date: Date.new(2026, 12, 10), clicks: 9, impressions: 90)

    week = ChartGranularity.new({by: "week"}, period: period)
    day = ChartGranularity.new({by: "day"}, period: period)

    expect(comparison.share(:clicks, week).first).to eq(50.0)
    expect(comparison.share(:clicks, day)[1..3]).to eq([75.0, 25.0, nil])
    expect(comparison.share(:impressions, day)[1..3]).to eq([75.0, 25.0, nil])
  end
end
