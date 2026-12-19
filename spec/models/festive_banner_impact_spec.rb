# encoding: UTF-8

require "rails_helper"

RSpec.describe FestiveBannerImpact, type: :model do
  let(:period) { Period.new({from: "2026-11-07", to: "2026-11-10"}) }

  def festive_day(day, shown:)
    FestiveBannerDay.collection.insert_one(
      "_id" => day,
      "day" => day,
      "occasions" => {
        "diwali" => {
          "countries" => {"IN" => {"shown" => shown, "suppressed" => 3}}
        }
      }
    )
  end

  def cls(value, rating)
    {
      name: "CLS",
      path: "/post/a",
      props: {"metric_value" => value, "metric_rating" => rating}
    }
  end

  before do
    # One per side is enough here; the minimums are checked on their own.
    stub_const("FestiveBannerImpact::MIN_SESSIONS", 1)
    stub_const("FestiveBannerImpact::MIN_CLS_READINGS", 1)

    festive_day("2026-11-08", shown: 5)
    # So a day with banner activity but no banner shown is proved to stay
    # among the other days.
    festive_day("2026-11-09", shown: 0)
    # So a banner day Mixpanel hasn't synced is proved to stay off both sides.
    festive_day("2026-11-10", shown: 4)

    2.times do
      mixpanel_visit(
        at: Time.zone.parse("2026-11-08 10:00"),
        pages: ["/post/a"],
        events: [cls(0.3, "poor")]
      )
    end
    2.times do
      mixpanel_visit(
        at: Time.zone.parse("2026-11-07 10:00"),
        pages: ["/post/a", "/post/b"],
        events: [cls(0.02, "good")]
      )
    end
    mixpanel_visit(
      at: Time.zone.parse("2026-11-09 10:00"),
      pages: ["/post/a", "/post/b"]
    )
  end

  it "splits synced days by whether the banner was shown on them" do
    impact = FestiveBannerImpact.new(period)

    expect(impact.banner_days.days).to eq(1)
    expect(impact.other_days.days).to eq(2)
    expect(impact.any?).to be(true)
  end

  it "sets bounce rate and pages per session on banner days against the rest" do
    impact = FestiveBannerImpact.new(period)

    expect(impact.banner_days.bounce_rate).to eq(1.0)
    expect(impact.other_days.bounce_rate).to eq(0.0)
    expect(impact.banner_days.pages_per_session).to eq(1.0)
    expect(impact.other_days.pages_per_session).to eq(2.0)
  end

  it "sets CLS on banner days against the rest" do
    impact = FestiveBannerImpact.new(period)

    expect(impact.banner_days.cls_p75).to eq(0.3)
    expect(impact.other_days.cls_p75).to eq(0.02)
    expect(impact.banner_days.cls_good_share).to eq(0.0)
    expect(impact.other_days.cls_good_share).to eq(1.0)
  end

  it "leaves the figures out below the minimums" do
    stub_const("FestiveBannerImpact::MIN_SESSIONS", 3)
    stub_const("FestiveBannerImpact::MIN_CLS_READINGS", 3)
    impact = FestiveBannerImpact.new(period)

    expect(impact.banner_days.bounce_rate).to be_nil
    expect(impact.banner_days.cls_p75).to be_nil
    expect(impact.other_days.bounce_rate).to eq(0.0)
  end

  it "has nothing to compare without days of both kinds" do
    only_banner = Period.new({from: "2026-11-08", to: "2026-11-08"})

    expect(FestiveBannerImpact.new(only_banner).any?).to be(false)
  end
end
