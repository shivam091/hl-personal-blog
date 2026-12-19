# encoding: UTF-8

require "rails_helper"

RSpec.describe EngagedViews, type: :model do
  around { |example|
    travel_to(Time.zone.parse("2026-10-14 12:00")) { example.run }
  }

  let(:period) { Period.new({from: "2026-10-10", to: "2026-10-13"}) }

  before do
    PageView.collection.insert_one(
      "_id" => "/a",
      "slug" => "/a",
      "countriesByDay" => {
        "2026-10-10" => {"IN" => 9},
        "2026-10-11" => {"IN" => 8},
        "2026-10-12" => {"IN" => 5},
        "2026-10-13" => {"IN" => 3}
      },
      "engagedByDay" => {"2026-10-11" => 1, "2026-10-12" => 4}
    )
  end

  it "counts from the first day with any, and reads a later day without any as none" do
    engaged = described_class.new(BlogStats.new(period))

    expect(engaged.daily).to eq([nil, 1, 4, 0])
    expect([engaged.total, engaged.views]).to eq([5, 16])
  end

  it "is complete only over a period counted from its first day" do
    stats = BlogStats.new(period)

    expect(described_class.new(stats)).not_to be_complete
    expect(described_class.new(stats, Period.new({
      from: "2026-10-11",
      to: "2026-10-13"
    }))).to be_complete
  end

  it "splits by page, and compares only with a period counted throughout" do
    PageView.collection.insert_one("_id" => "/b", "slug" => "/b", "engagedByDay" => {"2026-10-13" => 2})
    later = described_class.new(BlogStats.new(Period.new({
      from: "2026-10-13",
      to: "2026-10-13"
    })))

    expect(described_class.new(BlogStats.new(period)).by_page).to eq("/a" => 5, "/b" => 2)
    expect(described_class.new(BlogStats.new(period)).previous).to be_nil
    expect([later.by_page["/b"], later.previous.by_page["/a"]]).to eq([2, 4])
  end

  it "has none for a single country, since they're counted without one" do
    expect(described_class.new(BlogStats.new(period, country: "IN"))).not_to be_any
  end

  it "has none before they were ever counted" do
    PageView.collection.update_one({"_id" => "/a"}, {"$unset" => {"engagedByDay" => ""}})

    expect(described_class.new(BlogStats.new(period))).not_to be_any
  end

  describe "steps" do
    before do
      PageView.collection.update_one({"_id" => "/a"}, {
        "$set" => {
          "engagementByDay" => {
            "2026-10-12" => {"time" => 1},
            "2026-10-13" => {
              "time" => 3,
              "scroll" => 2,
              "move" => 2,
              "action" => 1
            }
          }
        }
      })
    end

    it "counts each from the first day they were told apart, against that day's views on" do
      engaged = described_class.new(BlogStats.new(period))

      expect(engaged.daily).to eq([nil, 1, 4, 2])
      expect(engaged.step_daily("time")).to eq([nil, nil, 5, 3])
      expect(described_class::STEPS.keys.map { |step| engaged.step_total(step) }).to eq([8, 6, 6, 1])
      expect(engaged.step_views).to eq(8)
    end

    it "splits each view under the furthest step it reached, so they add up to the first step" do
      engaged = described_class.new(BlogStats.new(period))

      expect(described_class::STEPS.keys.map do |step|
        engaged.furthest_daily(step)
      end).to eq([
        [nil, nil, 1, 1], [nil, nil, 0, 0], [nil, nil, 4, 1], [nil, nil, 0, 1]
      ])
    end

    it "has none in a period before they were told apart, or for a single country" do
      expect(described_class.new(BlogStats.new(Period.new({
        from: "2026-10-10",
        to: "2026-10-11"
      })))).not_to be_steps
      expect(described_class.new(BlogStats.new(period, country: "IN"))).not_to be_steps
    end
  end
end
