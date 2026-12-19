# encoding: UTF-8

require "rails_helper"

RSpec.describe FestiveBannerDay, type: :model do
  let(:period) { Period.new({from: "2026-11-08", to: "2026-11-09"}) }

  before do
    FestiveBannerDay.collection.insert_many([
      {
        "_id" => "2026-11-07",
        "day" => "2026-11-07",
        "occasions" => {"diwali" => {"countries" => {"IN" => {"shown" => 1}}}}
      },
      {
        "_id" => "2026-11-08",
        "day" => "2026-11-08",
        "occasions" => {"diwali" => {"countries" => {"IN" => {"shown" => 4}}}},
        "createdAt" => Time.zone.parse("2026-11-08T08:00:00Z")
      },
      {"_id" => "2026-11-10", "day" => "2026-11-10", "occasions" => {}}
    ])
  end

  it "reads the frontend's camelCase fields through snake_case aliases" do
    day = FestiveBannerDay.find("2026-11-08")

    expect(day.day).to eq("2026-11-08")
    expect(day.occasions).to eq("diwali" => {
      "countries" => {"IN" => {"shown" => 4}}
    })
    expect(day.created_at).to eq(Time.zone.parse("2026-11-08T08:00:00Z"))
  end

  it "selects the days of a period, ends included" do
    expect(FestiveBannerDay.within(period).map(&:day)).to eq(["2026-11-08"])
  end

  it "finds the first day recorded, and none when there isn't one" do
    expect(FestiveBannerDay.first_day).to eq(Date.new(2026, 11, 7))

    FestiveBannerDay.collection.delete_many({})
    expect(FestiveBannerDay.first_day).to be_nil
  end

  it "is read-only" do
    expect(FestiveBannerDay.new).to be_readonly
  end
end
