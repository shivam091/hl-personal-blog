# encoding: UTF-8

require "rails_helper"

RSpec.describe FestiveBannerStats, type: :model do
  let(:period) { Period.new({from: "2026-11-08", to: "2026-11-10"}) }

  before do
    FestiveBannerDay.collection.insert_many([
      {
        "_id" => "2026-11-08",
        "day" => "2026-11-08",
        "occasions" => {
          "diwali" => {
            "countries" => {
              "IN" => {
                "shown" => 30,
                "closed" => 12,
                "closed_fast" => 5,
                "closed_mid" => 4,
                "closed_slow" => 3,
                "closed_first_page" => 9,
                "closed_unsaved" => 1,
                "revealed" => 2,
                "suppressed" => 4
              },
              "US" => {"shown" => 6, "closed" => 5, "closed_fast" => 4},
              "T1" => {"shown" => 1}
            },
            "devices" => {
              "mobile" => {"shown" => 25, "closed" => 12},
              "desktop" => {"shown" => 12, "closed" => 5}
            },
            "themes" => {
              "light" => {"shown" => 20, "closed" => 6},
              "soft-dark" => {"shown" => 17, "closed" => 11}
            },
            "pages" => {
              "post" => {"closed" => 10},
              "home" => {"closed" => 7}
            }
          },
          "new-fest" => {"countries" => {"IN" => {"shown" => 2}}}
        }
      },
      {
        "_id" => "2026-11-09",
        "day" => "2026-11-09",
        "occasions" => {
          "diwali" => {
            "countries" => {"IN" => {"shown" => 10, "closed" => 2}},
            "pages" => {"home" => {"closed" => 2}}
          }
        }
      },
      {
        "_id" => "2026-11-20",
        "day" => "2026-11-20",
        "occasions" => {"diwali" => {"countries" => {"IN" => {"shown" => 99}}}}
      }
    ])
  end

  describe "the funnel" do
    it "adds each occasion's events over the period, most shown first" do
      rows = FestiveBannerStats.new(period).occasions

      expect(rows.map do |row|
        [row.key, row.shown, row.closed, row.closed_fast, row.suppressed]
      end).to eq([["diwali", 47, 19, 9, 4], ["new-fest", 2, 0, 0, 0]])
    end

    it "adds each country's events over every occasion, codes that mean no country under Unknown" do
      rows = FestiveBannerStats.new(period).countries

      expect(rows.map { |row| [row.key, row.shown, row.closed] })
        .to eq([["IN", 42, 14], ["US", 6, 5], ["ZZ", 1, 0]])
    end

    it "keeps to the country picked, totals and days shown included" do
      stats = FestiveBannerStats.new(period, country: "US")

      expect(stats.occasions.map do |row|
        [row.key, row.shown]
      end).to eq([["diwali", 6]])
      expect(stats.total.shown).to eq(6)
      expect(stats.days_shown).to eq("diwali" => 1)
    end

    it "totals every occasion" do
      expect(FestiveBannerStats.new(period).total.to_h).to include(
        key: "All",
        shown: 49,
        closed: 19,
        closed_unsaved: 1,
        revealed: 2
      )
    end

    it "counts the days each occasion was shown on" do
      expect(FestiveBannerStats.new(period).days_shown).to eq(
        "diwali" => 2,
        "new-fest" => 1
      )
    end
  end

  describe "the rates" do
    it "works out the close rate, and the shares of closes" do
      diwali = FestiveBannerStats.new(period).occasions.first

      expect(diwali.close_rate).to be_within(0.0001).of(19.0 / 47)
      expect(diwali.fast_share).to be_within(0.0001).of(9.0 / 19)
      expect(diwali.first_page_share).to be_within(0.0001).of(9.0 / 19)
      expect(diwali.kept_open).to eq(28)
    end

    it "leaves the close rate out below the minimum shown, and shares out with no closes" do
      us = FestiveBannerStats.new(period).countries.find do |row|
        row.key == "US"
      end
      new_fest = FestiveBannerStats.new(period).occasions.last

      expect(us.close_rate).to be_nil
      expect(new_fest.fast_share).to be_nil
    end

    it "floors kept open at none, as a close in one tab swaps the banner out in others" do
      counts = FestiveBannerStats::FUNNEL_EVENTS.to_h do |event|
        [event.to_sym, 0]
      end
      row = FestiveBannerStats::Funnel.new(
        key: "diwali",
        **counts,
        shown: 1,
        closed: 2
      )

      expect(row.kept_open).to eq(0)
    end
  end

  describe "over time" do
    it "gives each day's count over every occasion, none before recording began" do
      wider = Period.new({from: "2026-11-07", to: "2026-11-10"})

      expect(FestiveBannerStats.new(wider).daily(:shown))
        .to eq([nil, 39, 10, 0])
      expect(FestiveBannerStats.new(wider, country: "US").daily(:closed))
        .to eq([nil, 5, 0, 0])
    end

    it "marks the day each occasion was first shown in the period" do
      expect(FestiveBannerStats.new(period).first_days).to eq(
        Date.new(2026, 11, 8) => ["Diwali", "New fest"]
      )
    end
  end

  describe "the splits" do
    it "adds devices and themes over every country, most shown first" do
      stats = FestiveBannerStats.new(period)

      expect(stats.devices.map(&:to_h)).to eq([
        {key: "mobile", shown: 25, closed: 12},
        {key: "desktop", shown: 12, closed: 5}
      ])
      expect(stats.themes.map(&:key)).to eq(%w[light soft-dark])
      expect(stats.themes.last.close_rate).to be_within(0.0001).of(11.0 / 17)
    end

    it "adds where closes happened, most first" do
      expect(FestiveBannerStats.new(period).closes_by_page.to_a)
        .to eq([["post", 10], ["home", 9]])
    end
  end

  it "names occasions it knows, and falls back to the id's own words" do
    expect(FestiveBannerStats.occasion_name("diwali")).to eq("Diwali")
    expect(FestiveBannerStats.occasion_name("new-fest")).to eq("New fest")
  end

  it "says when recording began and whether the period has any" do
    stats = FestiveBannerStats.new(period)

    expect(stats.any?).to be(true)
    expect(stats.recording_since).to eq(Date.new(2026, 11, 8))

    empty = Period.new({from: "2026-10-01", to: "2026-10-02"})
    expect(FestiveBannerStats.new(empty).any?).to be(false)
  end

  it "exports each occasion and the total as CSV" do
    rows = CSV.parse(FestiveBannerStats.new(period).to_csv, headers: true)

    expect(rows.map do |row|
      [row["Occasion"], row["Days shown"], row["Shown"]]
    end).to eq(
      [["Diwali", "2", "47"], ["New fest", "1", "2"], ["All", nil, "49"]]
    )
    expect(rows.first["Close rate"]).to eq((19.0 / 47).round(4).to_s)
  end
end
