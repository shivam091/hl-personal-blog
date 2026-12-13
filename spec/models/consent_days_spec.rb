# encoding: UTF-8

require "rails_helper"

RSpec.describe ConsentDays do
  let(:baseline) { (Date.new(2026, 10, 1)..Date.new(2026, 10, 10)).to_a }
  let(:yesterday) { Date.new(2026, 10, 11) }

  # One page's views and consent states, and the banner's events, for each day given.
  def record(days, views: 100, pending: 10, shown: 30, answered: 25, mixpanel: 80)
    counts = ->(value) { days.to_h { |day| [day.iso8601, value] } }
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"slug" => "/post/a"}.merge(
      days.to_h { |day| ["countriesByDay.#{day.iso8601}", {"IN" => views}] },
      days.to_h { |day| ["consentByDay.#{day.iso8601}", {"granted" => views - pending, "pending" => pending}] }
    )}, upsert: true)
    counts.(nil).each_key do |day|
      ConsentChoice.collection.insert_one("_id" => day, "day" => day, "countries" => {"GB" => {"shown" => shown, "granted" => answered, "denied" => 0}})
    end
    days.each { |day| mixpanel_views("/post/a", mixpanel, date: day) }
  end

  it "judges each day against the middle of the days before it, once there are enough of them" do
    record(baseline)
    record([yesterday], mixpanel: 40, shown: 2)
    mixpanel_synced(yesterday + 1)

    days = described_class.new([yesterday])

    expect(days.usual(:mixpanel_ratio, yesterday)).to eq(0.8)
    expect(days.usual(:banner_per_pending, yesterday)).to eq(3.0)
    expect(days.day(yesterday).mixpanel_ratio).to eq(0.4)
    expect(days.day(yesterday).no_answer_share).to be_nil
    expect(described_class.new([baseline[3]]).usual(:mixpanel_ratio, baseline[3])).to be_nil
  end

  it "flags the days past each measure's line, leaving out days it can't say" do
    record(baseline)
    record([yesterday], mixpanel: 40, shown: 2)
    mixpanel_synced(yesterday + 1)

    measures = described_class.new(baseline.last(2) + [yesterday]).measures.index_by(&:field)

    expect(measures[:mixpanel_ratio].flagged).to eq([yesterday])
    expect(measures[:mixpanel_ratio].threshold.last).to be_within(0.0001).of(0.56)
    expect(measures[:banner_per_pending].flagged).to eq([yesterday])
    expect(measures[:no_answer_share].values.last).to be_nil
    expect(measures[:no_answer_share].flagged).to be_empty
  end

  it "leaves Mixpanel's share out on a day it hasn't synced, hasn't synced whole, or with too few of our views" do
    record([yesterday - 2], mixpanel: 0)
    record([yesterday], mixpanel: 40)
    expect(described_class.new([yesterday - 2]).day(yesterday - 2).mixpanel_ratio).to be_nil
    # Nothing later is synced, so the latest day may have been stored partway through.
    expect(described_class.new([yesterday]).day(yesterday).mixpanel_ratio).to be_nil
    mixpanel_synced(yesterday + 1)
    expect(described_class.new([yesterday]).day(yesterday).mixpanel_ratio).to eq(0.4)

    record([yesterday - 1], views: described_class::MIN_VIEWS - 1, mixpanel: 10)
    expect(described_class.new([yesterday - 1]).day(yesterday - 1).mixpanel_ratio).to be_nil
  end
end
