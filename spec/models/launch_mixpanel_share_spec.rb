# encoding: UTF-8

require "rails_helper"

RSpec.describe LaunchMixpanelShare, type: :model do
  let(:days) { Date.new(2026, 10, 10)..Date.new(2026, 10, 16) }

  def views(by_day)
    PageView.collection.insert_one(
      "_id" => "/post/new",
      "slug" => "/post/new",
      "countriesByDay" => by_day.transform_values { |count| {"IN" => count} }
    )
  end

  def analytics(path, day, count)
    mixpanel_views(path, count, date: Date.iso8601(day))
  end

  it "sets Mixpanel's human views of the entry against ours on the days Mixpanel has synced" do
    views("2026-10-10" => 60, "2026-10-11" => 40, "2026-10-16" => 500)
    analytics("/post/new", "2026-10-10", 20)
    analytics("/post/new", "2026-10-11", 10)
    analytics("/post/new/", "2026-10-11", 5)
    analytics("/post/newer", "2026-10-11", 99)
    mixpanel_views("/post/new", 50, date: Date.new(2026, 10, 11), bot: true)

    expect(described_class.new("/post/new", days).share).to eq(0.35)
  end

  it "has none when either side is under the minimum, or Mixpanel hasn't synced the days" do
    views("2026-10-10" => 100)
    expect(described_class.new("/post/new", days).share).to be_nil

    analytics("/post/new", "2026-10-10", ViewComparison::MIN_VIEWS - 1)
    expect(described_class.new("/post/new", days).share).to be_nil
  end
end
