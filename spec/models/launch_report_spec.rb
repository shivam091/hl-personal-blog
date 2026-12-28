# encoding: UTF-8

require "rails_helper"

RSpec.describe LaunchReport do
  let(:today) { Date.new(2026, 10, 20) }

  def post(slug, published:, views: {}, likes: {}, clicks: {}, analytics: {})
    entry = FeedEntry.create!(
      url: "https://blog.example.com#{slug}/",
      name: slug,
      type: "post",
      published_at: published.in_time_zone,
      last_modified_at: published.in_time_zone
    )
    PageView.collection.insert_one(
      "_id" => slug,
      "slug" => slug,
      "countriesByDay" => views.to_h do |date, count|
        [date.iso8601, {"IN" => count}]
      end
    )
    PageLike.collection.insert_one(
      "_id" => slug,
      "slug" => slug,
      "countriesByDay" => likes.to_h do |date, count|
        [date.iso8601, {"IN" => count}]
      end
    )
    clicks.each do |date, count|
      Google::SearchConsole::Stat.create!(
        date: date,
        page: entry.url,
        page_path: "#{slug}/",
        clicks: count,
        impressions: count * 10,
        position: 5.0
      )
    end
    analytics.each { |date, count| mixpanel_views(slug, count, date: date) }
    entry
  end

  it "sets each measure over the entry's first days beside the median of earlier entries at the same age" do
    entry = post(
      "/post/new",
      published: today - 7,
      views: {today - 7 => 30, today - 1 => 30, today => 50},
      likes: {today - 6 => 2},
      clicks: {today - 6 => 4},
      analytics: {today - 7 => 25}
    )
    start = Date.new(2026, 7, 1)
    [10, 20, 30].each_with_index do |count, index|
      published = start + index * 10
      post(
        "/post/old#{index}",
        published: published,
        views: {published => count, published + 7 => 100},
        likes: {published => 1},
        clicks: {published => count / 10},
        analytics: {published => count}
      )
    end
    Google::SearchConsole::Stat.create!(
      date: today,
      page: "https://blog.example.com/",
      page_path: "/",
      clicks: 0,
      impressions: 0
    )
    mixpanel_synced(today)

    report = described_class.new(entry, 7, today: today)

    expect(report.days).to eq((today - 7)..(today - 1))
    expect(report.measures.map do |measure|
      [measure.label, measure.value, measure.typical, measure.settled]
    end).to eq([
      ["Views", 60, 20, true],
      ["Likes", 2, 1, true],
      ["Google clicks", 4, 2, true],
      ["Google impressions", 40, 20, true],
      ["Mixpanel views", 25, 20, true]
    ])
    expect(report.measures.first.verdict).to eq(:above)
    expect(report.summary).to eq("ahead of the typical entry")
  end

  it "compares likes only with entries published once likes were dated" do
    entry = post("/post/new", published: today - 7, likes: {today - 7 => 4})
    start = Date.new(2026, 7, 1)
    3.times do |index|
      post("/post/undated#{index}", published: start + index, views: {start + index => 5})
    end
    3.times do |index|
      post("/post/dated#{index}", published: start + 20 + index, views: {start + 20 + index => 5}, likes: {start + 20 + index => 2})
    end

    likes = described_class.new(entry, 7, today: today).measures.find do |measure|
      measure.label == "Likes"
    end

    expect(likes.typical).to eq(2)
  end

  it "gives Bing's and Yandex's clicks and impressions once they have page figures" do
    entry = post("/post/new", published: today - 7)
    Bing::Stat.create!(
      report: "page",
      date: today - 5,
      page_path: "/post/new",
      clicks: 2,
      impressions: 9
    )
    Yandex::Stat.create!(
      report: "page",
      date: today - 6,
      page_path: "/post/new/",
      clicks: 3,
      impressions: 9
    )
    Yandex::Stat.create!(
      report: "page",
      date: today,
      page_path: "/post/new",
      clicks: 5,
      impressions: 9
    )

    clicks, impressions = %w[clicks impressions].map do |figure|
      described_class.new(entry, 7, today: today).measures.select do |measure|
        measure.label.end_with?(figure)
      end
    end

    expect(clicks.map do |measure|
      [measure.label, measure.value, measure.settled]
    end).to eq([["Google clicks", 0, false], ["Bing clicks", 2, false], ["Yandex clicks", 3, true]])
    expect(impressions.map(&:value)).to eq([0, 9, 9])
  end

  it "has nothing to compare with when too few earlier entries had a full first month" do
    entry = post("/post/new", published: today - 7, views: {today - 7 => 3})

    report = described_class.new(entry, 7, today: today)

    expect(report.measures.map(&:typical)).to all(be_nil)
    expect(report.measures.drop(2).map(&:settled)).to all(be(false))
    expect(report.summary).to eq("too few earlier entries to compare with")
  end
end
