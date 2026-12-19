# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Insights do
  let(:period) { Period.new(
    {from: "2026-10-01", to: "2026-10-11"},
    today: Date.new(2026, 10, 12)
  ) }
  let(:day) { Time.zone.parse("2026-10-10 18:00") }

  subject(:insights) { described_class.new(period) }

  def visits(path, count, at: day, **page)
    count.times do |index|
      mixpanel_visit(at: at + index.minutes, pages: [{path: path, **page}], **page.slice(:country))
    end
  end

  describe "pages" do
    before do
      mixpanel_visit(at: Time.zone.parse("2026-08-01 10:00"), pages: ["/"])
      visits("/post/up", 25, seconds: 120, scroll: 95)
      visits("/post/up", 5, at: Time.zone.parse("2026-09-25 10:00"), seconds: 120, scroll: 95)
      visits("/post/dull", 20, seconds: 5, scroll: 30, heading: "intro")
      visits("/post/down", 3, at: Time.zone.parse("2026-09-25 10:00"))
    end

    it "sets each page's views against the period before" do
      expect(insights.rising_pages.map do |row|
        [row.page_path, row.views, row.previous_views]
      end).to eq([["/post/dull", 20, 0], ["/post/up", 25, 5]])
      expect(insights.falling_pages.map(&:page_path)).to eq(["/post/down"])
    end

    it "picks out pages read for less time than the site's, and those least read to the end with where readers stop" do
      expect(insights.site_seconds_per_view).to eq((25 * 120 + 20 * 5) / 45.0)
      expect(insights.unengaging_pages.map(&:path)).to eq(["/post/dull"])
      expect(insights.read_through.map do |row|
        [row.path, row.read_through_rate]
      end).to eq([["/post/dull", 0.0], ["/post/up", 1.0]])
      expect(insights.site_read_through).to eq(25 / 45.0)
      expect(insights.top_stop(insights.read_through.first)).to have_attributes(heading: "intro", readers: 20, share: 1.0)
      expect(insights.to_csv("stops").lines.last.chomp).to eq("/post/dull,intro,20,1.0")
    end

    it "charts the site's read-through and views per bucket as the headline counts them, nil where nothing was stored" do
      days = [Date.new(2026, 10, 9), Date.new(2026, 10, 10), Date.new(2026, 10, 11)]
      expect(insights.trend(:views, days)).to eq([nil, 45, nil])
      expect(insights.trend(:read_through, days)).to eq([nil, 25 / 45.0, nil])
      expect(insights.trend(:views, [Date.new(2026, 9, 28), Date.new(2026, 10, 5)])).to eq([nil, 45])
    end

    it "follows the country picked" do
      visits("/post/up", 2, country: "GB")

      britain = described_class.new(period, country: "GB")
      expect(britain.rising_pages.map do |row|
        [row.page_path, row.views, row.previous_views]
      end).to eq([["/post/up", 2, 0]])
      expect(britain.totals.page_views).to eq(2)
    end
  end

  describe "landing pages, sites and channels" do
    before do
      mixpanel_visit(at: Time.zone.parse("2026-08-01 10:00"), pages: ["/"])
      mixpanel_visit(
        at: Time.zone.parse("2026-09-25 10:00"),
        pages: ["/post/up"],
        referring_domain: "news.ycombinator.com",
        source: "social",
        device_id: "loyal"
      )
      20.times do |index|
        mixpanel_visit(at: day + index.minutes, pages: ["/post/dull"], source: "search")
      end
      mixpanel_visit(at: day, pages: ["/post/up", "/post/dull"], referring_domain: "www.reddit.com", source: "social", device_id: "loyal")
      mixpanel_visit(at: day, pages: ["/post/up"], referring_domain: "news.ycombinator.com", source: "social")
      mixpanel_visit(at: day, pages: ["/post/up"], referring_domain: "harshal-ladhe.in", source: "internal")
    end

    it "finds landing pages engaging fewer sessions than the site" do
      expect(insights.leaking_landing_pages.map do |row|
        [row.key, row.sessions]
      end).to eq([["/post/dull", 20]])
    end

    it "lists referring sites, new ones apart, leaving out the blog itself" do
      expect(insights.referring_sites.map do |row|
        [row.host, row.sessions, row.previous_sessions]
      end)
        .to eq([["news.ycombinator.com", 1, 1], ["reddit.com", 1, 0]])
      expect(insights.new_referring_sites.map(&:host)).to eq(["reddit.com"])
    end

    it "credits new visitors to the channel of their first visit, and counts those back" do
      social = insights.channels.find { |row| row.source == "social" }
      expect(social).to have_attributes(sessions: 2, previous_sessions: 1, visitors: 2, new_visitors: 1, returning_visitors: 1)
    end
  end

  describe "content groups" do
    before do
      2.times do |index|
        mixpanel_visit(at: day + index.minutes, pages: [
          {
            path: "/post/a",
            group: "post",
            category: "css",
            tags: %w[css grid],
            seconds: 60,
            scroll: 100
          }
        ])
      end
      mixpanel_visit(at: day, pages: [
        {
          path: "/tutorial/b",
          group: "tutorial",
          category: "css",
          tags: %w[css],
          seconds: 30,
          scroll: 40
        }
      ])
      mixpanel_visit(at: day, pages: ["/old"])
    end

    it "joins each type's pages to their own reading, and the sessions that saw them" do
      expect(insights.content_groups.map do |row|
        [row.name, row.pages, row.views, row.sessions, row.engagement_rate, row.read_rate]
      end).to eq([
        ["post", 1, 2, 2, 1.0, 1.0], ["(not set)", 1, 1, 1, 0.0, nil], ["tutorial", 1, 1, 1, 1.0, 0.0]
      ])
      expect(insights.content_groups(:content_category).map do |row|
        [row.name, row.views]
      end).to eq([["css", 3], ["(not set)", 1]])
    end

    it "counts a page under each of its tags" do
      expect(insights.content_groups(:content_tags).map do |row|
        [row.name, row.views]
      end).to eq([["css", 3], ["grid", 2], ["(not set)", 1]])
      expect(insights.to_csv("tags").lines.second.chomp).to eq("css,2,3,3,1.0,50.0,2,0.6667")
    end
  end

  describe "when readers come" do
    it "counts views by weekday and hour in the app's time zone" do
      mixpanel_visit(at: Time.zone.parse("2026-10-06 18:10"), pages: ["/a", "/b"])

      expect(insights.views_by_day["Tuesday"]).to eq(2)
      expect(insights.views_by_hour["18:00"]).to eq(2)
    end
  end

  describe "outbound links" do
    def click(path, href, id: SecureRandom.hex(4))
      mixpanel_visit(id: id, at: day, pages: [path], events: [
        {
          name: "contact_link_clicked",
          path: path,
          props: {"destination" => href}
        }
      ])
    end

    before do
      click("/post/a", "https://developer.mozilla.org/en-US/docs/Web/CSS/grid")
      click("/post/a", "https://developer.mozilla.org/en-US/docs/Web/CSS/grid")
      click("/post/b", "https://developer.mozilla.org/en-US/docs/Web/CSS/grid")
      click("/post/b", "https://bad.example.com/")
      click("/post/b", "/post/a")
      click("/post/b", "https://harshal-ladhe.in/post/a")
      mixpanel_visit(at: day, pages: ["/post/c"], events: [
        {
          name: "contact_link_clicked",
          path: "/post/c",
          props: {"destination" => "github.com"}
        }
      ])
      Google::SafeBrowsing::LinkCheck.create!(
        url: "https://bad.example.com/",
        threat_types: ["MALWARE"]
      )
    end

    it "ranks links off the blog by clicks with the pages they were clicked from and their safety" do
      expect(insights.outbound_links.map do |row|
        [row.url, row.clicks, row.readers, row.pages, row.check&.flagged?]
      end).to eq([
        ["https://developer.mozilla.org/en-US/docs/Web/CSS/grid", 3, 3, 2, nil],
        ["https://bad.example.com/", 1, 1, 1, true]
      ])
    end

    it "sums clicks by site and by the page they left from" do
      expect(insights.outbound_sites).to eq("developer.mozilla.org" => 3, "bad.example.com" => 1)
      expect(insights.outbound_pages.map do |row|
        [row.page_path, row.clicks, row.views, row.rate]
      end).to eq([
        ["/post/a", 2, 2, 1.0], ["/post/b", 2, 4, 0.5]
      ])
    end
  end

  describe "speed against read-through" do
    def page(path, read:, lcp_ms:)
      visits(path, described_class::MIN_VIEWS - read, seconds: 10, scroll: 20)
      visits(path, read, seconds: 60, scroll: 100)
      Google::PageSpeed::Result.create!(
        url: "https://blog.example.com#{path}",
        page_path: path,
        strategy: "mobile",
        lab_lcp_ms: lcp_ms,
        performance: 0.5
      )
    end

    def lcp(path, value, count)
      mixpanel_visit(at: day, pages: [path], events: Array.new(count) do
        {name: "LCP", path: path, props: {"metric_value" => value}}
      end)
    end

    it "joins each well-read page's lab LCP to its read-through while readers have reported too little" do
      page("/post/fast", read: 18, lcp_ms: 1200)

      expect(insights.speed_source).to eq(:lab)
      expect(insights.speed_points.map do |point|
        [point.page_path, point.lcp_ms, point.read_through]
      end).to eq([["/post/fast", 1200.0, 0.9]])
    end

    it "prefers readers' p75 LCP from enough reports, keeping the lab run as the alternative" do
      page("/post/slow", read: 4, lcp_ms: 1500)
      lcp("/post/slow", 5000, 10)

      expect(insights.speed_source).to eq(:readers)
      expect(insights.speed_points.map do |point|
        [point.page_path, point.lcp_ms, point.source]
      end).to eq([["/post/slow", 5000.0, :readers]])
    end

    it "correlates load time with read-through once enough pages have both" do
      {
        "/a" => [1000, 18],
        "/b" => [2000, 16],
        "/c" => [3000, 12],
        "/d" => [4000, 10]
      }.each do |path, (lcp_ms, read)|
        page(path, read: read, lcp_ms: lcp_ms)
      end
      expect(insights.speed_correlation).to be_nil

      page("/e", read: 6, lcp_ms: 5000)
      expect(described_class.new(period).speed_correlation).to be_within(0.01).of(-0.99)
    end
  end
end
