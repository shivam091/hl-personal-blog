# encoding: UTF-8

require "rails_helper"

RSpec.describe ConsentStats, type: :model do
  let(:period) { Period.new({from: "2026-10-10", to: "2026-10-12"}) }

  before do
    ConsentChoice.collection.insert_many([
      {
        "_id" => "2026-10-10",
        "day" => "2026-10-10",
        "countries" => {
          "GB" => {"shown" => 10, "granted" => 3, "denied" => 5, "changed" => 1},
          "DE" => {"shown" => 2, "granted" => 3}
        }
      },
      {
        "_id" => "2026-10-11",
        "day" => "2026-10-11",
        "countries" => {"GB" => {"shown" => 5, "granted" => 1, "denied" => 1}}
      },
      {
        "_id" => "2026-10-20",
        "day" => "2026-10-20",
        "countries" => {"GB" => {"shown" => 99}}
      }
    ])
    PageView.collection.insert_many([
      {
        "_id" => "/a",
        "slug" => "/a",
        "consentByDay" => {
          "2026-10-10" => {"granted" => 20, "denied" => 10, "unset" => 70},
          "2026-10-11" => {"denied" => 5, "unset" => 45},
          "2026-10-20" => {"denied" => 9}
        }
      },
      {
        "_id" => "/b",
        "slug" => "/b",
        "consentByDay" => {"2026-10-10" => {"denied" => 2, "unset" => 8}}
      },
      {"_id" => "/old", "slug" => "/old"}
    ])
  end

  describe "the banner funnel" do
    it "adds each country's events over the period, busiest first" do
      rows = ConsentStats.new(period).countries

      expect(rows.map do |row|
        [row.country, row.shown, row.granted, row.denied, row.changed]
      end)
        .to eq([["GB", 15, 4, 6, 1], ["DE", 2, 3, 0, 0]])
    end

    it "works out no answer and the acceptance rate, flooring a negative no answer at none" do
      gb, de = ConsentStats.new(period).countries

      expect(gb.no_answer).to eq(5)
      expect(gb.acceptance_rate).to eq(0.4)
      expect(de.no_answer).to eq(0)
      expect(ConsentStats::Funnel.new(
        country: "FR",
        shown: 0,
        granted: 0,
        denied: 0,
        changed: 0
      ).acceptance_rate).to be_nil
    end

    it "totals every country, or keeps to the one picked" do
      expect(ConsentStats.new(period).total.to_h).to include(shown: 17, granted: 7, denied: 6)
      expect(ConsentStats.new(period, country: "DE").countries.map(&:country)).to eq(["DE"])
    end

    it "adds up the codes that mean no country under Unknown" do
      ConsentChoice.collection.insert_one(
        "_id" => "2026-10-12",
        "day" => "2026-10-12",
        "countries" => {"UNKNOWN" => {"shown" => 2}, "T1" => {"shown" => 1}}
      )

      expect(ConsentStats.new(period, country: CountryCodes::UNKNOWN).total.shown).to eq(3)
      expect(CountryBanners.new(period).shown(CountryCodes::UNKNOWN)).to eq(3)
    end

    it "reports whether anything was recorded and since when" do
      expect(ConsentStats.new(period)).to be_any
      expect(ConsentStats.new(Period.new({from: "2026-09-01", to: "2026-09-02"}))).not_to be_any
      expect(ConsentStats.new(period).recording_since).to eq(Date.new(2026, 10, 10))
    end
  end

  describe "views by consent state" do
    it "adds every page's views over the period, leaving out pages without a split" do
      stats = ConsentStats.new(period)

      expect(stats.views_by_state).to eq("granted" => 20, "denied" => 17, "unset" => 123)
      expect(stats.tracked_views).to eq(160)
      expect(stats.views_tracked_since).to eq(Date.new(2026, 10, 10))
    end
  end

  it "exports the funnel with a row for the total" do
    csv = CSV.parse(ConsentStats.new(period).to_csv, headers: true)

    expect(csv.map do |row|
      [row["Country"], row["Banner shown"], row["Acceptance rate"]]
    end).to eq([["GB", "15", "0.4"], ["DE", "2", "1.0"], ["All", "17", "0.5385"]])
  end

  describe "#banner_health" do
    it "sets banners shown against the views from readers it was due to ask, and counts views with no country" do
      PageView.collection.delete_many({})
      PageView.collection.insert_one(
        "_id" => "/a",
        "slug" => "/a",
        "countriesByDay" => {
          "2026-10-10" => {"GB" => 30, "UNKNOWN" => 10}
        },
        "consentByDay" => {"2026-10-10" => {"pending" => 30, "granted" => 10}}
      )

      health = ConsentStats.new(period).banner_health

      expect(health).to have_attributes(shown: 17, pending_views: 30, views: 40)
      expect(health.pending_per_banner).to eq(30.0 / 17)
    end

    it "reads no ratio without banners or views" do
      health = ConsentStats::BannerHealth.new(
        shown: 0,
        pending_views: 5,
        views: 0,
        unknown_country_views: 0
      )

      expect([health.pending_per_banner, health.unknown_country_share]).to eq([nil, nil])
    end
  end
end
