# encoding: UTF-8

require "rails_helper"

RSpec.describe ContentStats do
  let(:today) { Date.new(2026, 10, 12) }
  let(:period) { Period.new(
    {from: "2026-10-06", to: "2026-10-12"},
    today: today
  ) }

  def entry(path, type:, published:, updated: published, tags: [])
    FeedEntry.create!(
      url: "https://blog.example.com#{path}",
      name: path.delete_prefix("/post/").humanize,
      type: type,
      published_at: Time.zone.parse(published),
      last_modified_at: Time.zone.parse(updated),
      tags: tags
    )
  end

  before do
    css = Tag.create!(name: "css")
    entry("/post/old", type: "post", published: "2025-01-01", tags: [css])
    entry("/post/new", type: "post", published: "2026-10-08", tags: [css])
    entry("/post/tip", type: "snippet", published: "2026-05-01")

    PageView.collection.insert_many([
      {
        "_id" => "/post/old",
        "slug" => "/post/old",
        "countriesByDay" => {"2026-10-07" => {"IN" => 150}}
      },
      {
        "_id" => "/post/new",
        "slug" => "/post/new",
        "countriesByDay" => {"2026-10-09" => {"IN" => 10}}
      }
    ])

    PageLike.collection.insert_one(
      "_id" => "/post/old",
      "slug" => "/post/old",
      "likeCount" => 3,
      "countriesByDay" => {"2026-10-07" => {"IN" => 3}}
    )

    old = SitemapPage.create!(
      url: "https://blog.example.com/post/old",
      last_modified_at: Time.zone.parse("2025-01-01")
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: old,
      verdict: "PASS"
    )
    SitemapPage.create!(
      url: "https://blog.example.com/post/tip",
      last_modified_at: Time.zone.parse("2026-05-01")
    )

    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 7),
      page: "https://blog.example.com/post/old",
      page_path: "/post/old",
      clicks: 4,
      impressions: 90,
      position: 6.0
    )
  end

  subject(:content) do
    described_class.new(
      BlogStats.new(period),
      search: Google::SearchConsole::Summary.new(period)
    )
  end

  it "compares the kinds of content per entry" do
    posts = content.by_type.find { |row| row[:type] == "post" }

    expect(posts).to include(entries: 2, published: 1, views: 160, likes: 3, clicks: 4, average_views: 80.0)
    expect(content.by_type.find { |row| row[:type] == "tutorial" }).to include(entries: 0, average_views: nil)
  end

  it "counts how far entries get from publishing to being liked" do
    expect(content.funnel.map(&:to_a)).to eq([
      ["Published", 3, nil],
      ["In the sitemap", 2, nil],
      ["Indexed", 1, "Google"],
      ["Shown", 1, "Google"],
      ["Clicked", 1, "Google"],
      ["Read", 2, nil],
      ["Liked", 1, nil]
    ])
  end

  context "with Bing and Yandex" do
    let(:tip) { SitemapPage.find_by(url: "https://blog.example.com/post/tip") }

    subject(:content) do
      described_class.new(
        BlogStats.new(period),
        search: Google::SearchConsole::Summary.new(period),
        engines: [Bing::Insights.new(period), Yandex::Insights.new(period)]
      )
    end

    before do
      Bing::Stat.create!(
        report: "page",
        date: Date.new(2026, 10, 9),
        page_path: "/post/tip",
        impressions: 5
      )
      Bing::UrlInfo.create!(sitemap_page: tip, url: tip.url, http_status: 200)
    end

    it "gives each synced engine its own steps, leaving out one never synced" do
      steps = content.funnel.select do |step|
        step.group && step.group != "Google"
      end

      expect(steps.map(&:to_a)).to eq([["Crawled", 1, "Bing"], ["Shown", 1, "Bing"], ["Clicked", 0, "Bing"]])

      Yandex::Stat.create!(
        report: "page",
        date: Date.new(2026, 10, 9),
        page_path: "/post/old",
        impressions: 5,
        clicks: 1
      )
      Yandex::UrlStatus.create!(
        sitemap_page: tip,
        url: tip.url,
        state: "excluded"
      )
      steps = described_class.new(
        BlogStats.new(period),
        engines: [Yandex::Insights.new(period)]
      ).funnel.select { |step| step.group == "Yandex" }
      expect(steps.map(&:to_a)).to eq([["In search", 0, "Yandex"], ["Shown", 1, "Yandex"], ["Clicked", 1, "Yandex"]])
    end

    it "has no earlier count for an engine not synced that far back" do
      PageView.collection.update_one({"_id" => "/post/old"}, {"$set" => {"countriesByDay.2026-10-01" => {"IN" => 1}}})
      shown = -> {
        described_class.new(
          BlogStats.new(period),
          engines: [Bing::Insights.new(period)]
        ).previous.funnel.find do |step|
          step.group == "Bing" && step.name == "Shown"
        end.count
      }

      expect(shown.call).to be_nil
      Bing::Stat.create!(
        report: "page",
        date: period.previous.from,
        page_path: "/post/tip",
        impressions: 5
      )
      expect(shown.call).to eq(1)
    end

    it "gives each kind's clicks by engine, and each entry's in the CSV" do
      Bing::Stat.create!(
        report: "page",
        date: Date.new(2026, 10, 9),
        page_path: "/post/old",
        clicks: 2,
        impressions: 5
      )

      expect(content.by_type.find { |row| row[:type] == "post" }).to include(
        clicks: 4,
        impressions: 90,
        engine_clicks: {"Bing" => 2},
        engine_impressions: {"Bing" => 5}
      )
      expect(content.tags.first).to include(engine_clicks: {"Bing" => 2}, search_clicks: 6)
      expect(CSV.parse(content.to_csv, headers: true).find do |row|
        row["Title"] == "Old"
      end.values_at("Google clicks", "Bing clicks", "Bing impressions")).to eq(%w[4 2 5])
    end

    it "names the engines showing an entry Google doesn't" do
      expect(content.not_in_search.to_h do |item|
        [item.path, content.shown_elsewhere(item)]
      end).to eq("/post/tip" => ["Bing"], "/post/new" => [])
      expect(CSV.parse(content.to_csv("not-in-search"), headers: true).map do |row|
        row["Shown in"]
      end).to eq(["Bing", ""])
    end
  end

  it "suggests refreshing stale entries that are still read" do
    expect(content.refresh_candidates(today: today).map(&:path)).to eq(["/post/old"])
  end

  it "adds up tags" do
    expect(content.tags).to eq([
      {
        tag: "css",
        paths: %w[/post/new /post/old],
        entries: 2,
        views: 160,
        likes: 3,
        clicks: 4,
        impressions: 90,
        engine_clicks: {},
        engine_impressions: {},
        search_clicks: 4,
        average_views: 80.0,
        like_rate: 3 / 160.0
      }
    ])
  end

  it "adds up categories, counting an entry in each of its own" do
    guides = Category.create!(name: "Guides")
    web = Category.create!(name: "Web")
    FeedEntry.find("https://blog.example.com/post/old").update!(categories: [guides, web])
    FeedEntry.find("https://blog.example.com/post/new").update!(categories: [web])

    expect(content.categories).to eq([
      {
        category: "Web",
        paths: %w[/post/new /post/old],
        entries: 2,
        views: 160,
        likes: 3,
        clicks: 4,
        impressions: 90,
        engine_clicks: {},
        engine_impressions: {},
        search_clicks: 4,
        average_views: 80.0,
        like_rate: 3 / 160.0
      },
      {
        category: "Guides",
        paths: %w[/post/old],
        entries: 1,
        views: 150,
        likes: 3,
        clicks: 4,
        impressions: 90,
        engine_clicks: {},
        engine_impressions: {},
        search_clicks: 4,
        average_views: 150.0,
        like_rate: 3 / 150.0
      }
    ])
  end

  it "gives each entry in its first six months by the period's end its age then, in months" do
    entry("/post/half-a-year-on", type: "post", published: "2026-04-12")
    entry("/post/a-year-on", type: "post", published: "2025-10-12")
    points = content.decay_points.to_h do |point|
      [point.item.path, [point.age_months, point.item.views]]
    end

    expect(points).to eq("/post/new" => [0.1, 10], "/post/tip" => [5.4, 0], "/post/half-a-year-on" => [6.0, 0])
  end

  it "counts entries published per month for a year" do
    months = content.cadence(today: today)

    expect(months.size).to eq(12)
    expect(months.last).to eq([
      Date.new(2026, 10, 1),
      {
        "post" => 1,
        "tutorial" => 0,
        "snippet" => 0,
        "series" => 0,
        "project" => 0,
        "goodie" => 0
      }
    ])
  end

  it "lays twelve whole months out in Monday-first weeks up to today, blank before the first" do
    weeks = content.calendar(today: today)

    expect(weeks.size).to eq(51)
    expect(weeks.first.map { |day| day&.date }).to eq([nil] * 5 + [Date.new(2025, 11, 1), Date.new(2025, 11, 2)])
    expect(weeks.last.map(&:date)).to eq([today])
    days = weeks.flatten.compact
    expect(days.select { |day| day.date.day == 1 }.size).to eq(12)
    published = days.reject { |day| day.entries.empty? }
    expect(published.map { |day| [day.date, day.entries.map(&:url)] }).to eq([
      [Date.new(2026, 5, 1), ["https://blog.example.com/post/tip"]],
      [Date.new(2026, 10, 8), ["https://blog.example.com/post/new"]]
    ])
  end

  it "narrows the calendar to one type of entry, showing every entry for an unknown one" do
    published = ->(type) {
      content.calendar(type: type, today: today).flatten.compact.reject do |day|
        day.entries.empty?
      end.map(&:date)
    }

    expect(published.call("snippet")).to eq([Date.new(2026, 5, 1)])
    expect(published.call("$where")).to eq([Date.new(2026, 5, 1), Date.new(2026, 10, 8)])
  end

  it "bands entries by how long after publishing they were last updated" do
    entry("/post/fixed", type: "post", published: "2026-09-01", updated: "2026-09-04")
    entry("/post/revisited", type: "post", published: "2025-06-01", updated: "2026-03-01")

    updates = content.updates

    expect(updates.bands).to eq("Never" => 3, "Within a week" => 1, "Within a month" => 0, "Within 6 months" => 0, "Later" => 1)
    expect(updates.updated).to eq(2)
    expect(updates.median_days).to eq(138)
    expect(updates.latest.map(&:path)).to eq(["/post/fixed", "/post/revisited"])
  end

  describe "publishing rhythm" do
    before { entry("/post/mid", type: "post", published: "2026-09-30") }

    it "measures the waits between publishing days" do
      expect(content.gaps.map { |gap| [gap.from, gap.to, gap.days] }).to eq([
        [Date.new(2025, 1, 1), Date.new(2026, 5, 1), 485],
        [Date.new(2026, 5, 1), Date.new(2026, 9, 30), 152],
        [Date.new(2026, 9, 30), Date.new(2026, 10, 8), 8]
      ])
    end

    it "sums up the gaps and the weekly streaks" do
      rhythm = content.rhythm(today: today)

      expect(rhythm.since_last).to eq(4)
      expect(rhythm.median_gap).to eq(152)
      expect(rhythm.longest_gap.days).to eq(485)
      expect([rhythm.longest_streak.from, rhythm.longest_streak.weeks]).to eq([Date.new(2026, 9, 28), 2])
      expect(rhythm.current_streak).to eq(2)
    end

    it "measures one type of entry on its own, and every entry for an unknown type" do
      expect(content.gaps(type: "post").map do |gap|
        [gap.from, gap.to, gap.days]
      end).to eq([
        [Date.new(2025, 1, 1), Date.new(2026, 9, 30), 637],
        [Date.new(2026, 9, 30), Date.new(2026, 10, 8), 8]
      ])
      expect(content.rhythm(type: "snippet", today: today).since_last).to eq(164)
      expect(content.rhythm(type: "tutorial", today: today)).to be_nil
      expect(content.gaps(type: "$where").size).to eq(3)
    end

    it "ends the current streak once a whole week passes without an entry" do
      expect(content.rhythm(today: Date.new(2026, 10, 18)).current_streak).to eq(2)
      expect(content.rhythm(today: Date.new(2026, 10, 19)).current_streak).to eq(0)
    end
  end

  describe "entries not shown in search" do
    it "lists them oldest first, with the first step each hasn't reached" do
      rows = content.not_in_search

      expect(rows.map(&:path)).to eq(["/post/tip", "/post/new"])
      expect(rows.map(&:search_gap)).to eq(["Not indexed", "Not in the sitemap"])
      expect(rows.map { |item| content.new_entry?(item) }).to eq([false, true])
    end

    it "lists none before Search Console has been synced" do
      Google::SearchConsole::Stat.delete_all

      expect(content.not_in_search).to eq([])
    end
  end

  describe "search readers" do
    before do
      Google::SearchConsole::Stat.create!(
        date: Date.new(2026, 10, 8),
        page: "https://blog.example.com/post/old",
        page_path: "/post/old",
        clicks: 20,
        impressions: 200,
        position: 5.0
      )
      Google::SearchConsole::Stat.create!(
        date: Date.new(2026, 10, 8),
        page: "https://blog.example.com/post/tip",
        page_path: "/post/tip",
        clicks: 12,
        impressions: 100,
        position: 4.0
      )

      at = Time.zone.parse("2026-10-08 10:00")
      20.times do |index|
        mixpanel_visit(
          at: at,
          pages: [
            {path: "/post/old", seconds: index < 4 ? 50 : 0}
          ],
          source: "search"
        )
      end
      10.times do |index|
        mixpanel_visit(
          at: at,
          pages: [
            {path: "/post/tip", seconds: index < 9 ? 10 : 0}
          ],
          source: "search"
        )
      end
      3.times do
        mixpanel_visit(at: at, pages: [{path: "/post/old", seconds: 60}], source: "direct")
      end
    end

    it "puts Mixpanel's search visits beside the entry's search clicks" do
      old = content.search_readers.find { |row| row.item.path == "/post/old" }

      expect(old).to have_attributes(
        sessions: 20,
        engagement_rate: 0.2,
        engagement_seconds_per_session: 10.0,
        below_site: true
      )
      expect(old.item.clicks).to eq(24)
    end

    it "picks out entries clicked from search whose readers engage less than the site's search readers" do
      expect(content.site_search_engagement_rate).to eq(13 / 30.0)
      expect(content.search_leaks.map { |row| row.item.path }).to eq(["/post/old"])
    end
  end

  describe "most viewed" do
    it "ranks every entry by views, quiet ones last" do
      expect(content.most_viewed.map { |item| [item.path, item.views] })
        .to eq([["/post/old", 150], ["/post/new", 10], ["/post/tip", 0]])
    end

    it "can be limited" do
      expect(content.most_viewed(limit: 1).map(&:path)).to eq(["/post/old"])
    end
  end

  describe "reading" do
    before do
      at = Time.zone.parse("2026-10-08 10:00")
      30.times do |index|
        mixpanel_visit(at: at, device_id: "old-#{index % 15}", pages: [
          {
            path: "/post/old",
            seconds: 100,
            scroll: index < 21 ? 95 : 50,
            heading: "grid-areas"
          }
        ])
      end
      20.times do |index|
        mixpanel_visit(at: at, pages: [
          {path: "/post/new", seconds: 20, scroll: index < 5 ? 100 : 10}
        ])
      end
      5.times do
        mixpanel_visit(at: at, pages: [{path: "/post/tip", seconds: 10}])
      end
    end

    it "gives each well-read entry's engaged time per reader and read-through, most read first" do
      expect(content.reading.map do |row|
        [row.item.path, row.views, row.engagement_seconds_per_reader, row.read_through]
      end)
        .to eq([["/post/old", 30, 200.0, 0.7], ["/post/new", 20, 20.0, 0.25]])
      expect(content.reading.first.stop).to eq("grid-areas")
    end

    it "measures them against the whole site" do
      expect(content.site_engagement_seconds_per_reader).to eq(3450 / 40.0)
      expect(content.site_read_through).to eq(26 / 55.0)
      expect(content.scrolls?).to be(true)
    end
  end
end
