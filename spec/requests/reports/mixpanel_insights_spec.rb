# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel insights report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  let(:now) { Time.zone.parse("2026-10-06 18:00") }
  let(:before) { Time.zone.parse("2026-09-10 10:00") }

  def visits(count, at: now, **options)
    count.times { |index| mixpanel_visit(at: at + index.minutes, **options) }
  end

  before do
    # A visit older than the period before, so that period reads as synced.
    mixpanel_visit(at: Time.zone.parse("2026-08-01 10:00"), pages: ["/"])
    visits(
      25,
      pages: [
        {
          path: "/post/up",
          seconds: 120,
          scroll: 95,
          group: "tutorial",
          category: "css",
          tags: %w[css]
        }
      ],
      source: "search"
    )
    visits(4, at: before, pages: ["/post/up"])
    visits(2, pages: [{path: "/post/down", seconds: 60, scroll: 50}])
    visits(20, at: before, pages: ["/post/down"])
    visits(
      20,
      pages: [
        {path: "/post/dull", seconds: 4, scroll: 20, heading: "setup"}
      ],
      referring_domain: "www.reddit.com",
      source: "social"
    )
    mixpanel_visit(at: before, pages: ["/post/up"], referring_domain: "news.ycombinator.com", source: "social")
    mixpanel_visit(at: now, pages: ["/post/up"], referring_domain: "news.ycombinator.com", source: "social")
  end

  it "picks out pages gaining and losing readers, pages and landing pages that don't hold them, and new sites" do
    get reports_mixpanel_insights_path

    expect(response).to have_http_status(:ok)
    cells = ->(id) {
      page.css("##{id} ~ div table tbody td:first-child").map do |td|
        td.text.strip
      end
    }
    expect(cells.("rising-pages")).to eq(["/post/up", "/post/dull"])
    expect(cells.("falling-pages")).to eq(["/post/down"])
    expect(cells.("unengaging-pages")).to eq(["/post/dull"])
    expect(cells.("read-through")).to eq(["/post/dull", "/post/up"])
    expect(page.at_css("#read-through ~ div tbody tr").text.squish).to include("#setup")
    expect(cells.("reader-stops")).to eq(["/post/dull"])
    expect(cells.("leaking-landing-pages")).to eq(["/post/dull"])
    expect(cells.("new-sites")).to eq(["reddit.com"])
    expect(cells.("channels")).to eq(["search", "social", "direct"])
    expect(page.at_css("#channels ~ div table tbody tr").text.squish).to start_with("search 25 (new) 25 0")
    expect(page.text.squish).to include("Busiest: Tuesday, around 18:00.")
    expect(page.text).to include("Mixpanel")
    expect(page.text).not_to match(/\bGA\b|Google Analytics/)
  end

  it "charts each headline figure on its own tab, against the period before, marking posts published" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/up",
      name: "Up",
      type: "post",
      published_at: Time.zone.parse("2026-10-06 09:00"),
      last_modified_at: Time.zone.parse("2026-10-06 09:00")
    )
    # The same day of the period before, so it lines up under the 6th.
    visits(4, at: Time.zone.parse("2026-09-26 10:00"), pages: ["/post/up"])

    get reports_mixpanel_insights_path(from: "2026-10-01", to: "2026-10-10", trend: "goals")

    tabs = page.css("[role=tab]")
    expect(tabs.map { |tab| tab.text.strip }).to eq(["Visitors", "Views", "Engagement rate", "Reading time", "Read-through rate", "Goal sessions"])
    expect(tabs.map { |tab| tab["aria-selected"] }).to eq(%w[false false false false false true])
    expect(page.css("[role=tabpanel]").reject { |panel| panel.key?("hidden") }.map do |panel|
      panel["id"]
    end).to eq(["trend-panel-goals"])

    day = page.css("#trend-panel-views rect[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])
    end.find { |tip| tip["rows"].any? { |row| row["value"] == "Up" } }
    expect(day["rows"].map { |row| row["value"] }).to eq(["48", "Up", "4"])
    expect(day["rows"][1]["name"]).to eq("Published")
  end

  it "sets pages, landing pages and content types against the period before, and shows no changes with No comparison" do
    get reports_mixpanel_insights_path

    expect(page.at_css("#unengaging-pages ~ div tbody tr").text.squish).to include("/post/dull 20 (new)")
    expect(page.at_css("#leaking-landing-pages ~ div tbody tr").text.squish).to include("20 (new)")
    expect(page.at_css("#read-through ~ div tbody tr").text.squish).to include("20 (new)")

    get reports_mixpanel_insights_path(compare: "off")

    expect(page.at_css("#unengaging-pages ~ div tbody tr").text.squish).not_to include("(")
    expect(page.at_css("#leaking-landing-pages ~ div tbody tr").text.squish).not_to include("(new)")
    expect(page.at_css("#rising-pages").parent.text).to include("Pick a comparison in the Compare menu")
    expect(page.at_css("#new-sites").parent.text).to include("Pick a comparison in the Compare menu")
  end

  it "plots each tested page's phone load time against its read-through" do
    Google::PageSpeed::Result.create!(
      url: "https://blog.example.com/post/up",
      page_path: "/post/up",
      strategy: "mobile",
      lab_lcp_ms: 4500,
      performance: 0.4
    )

    get reports_mixpanel_insights_path

    dot = JSON.parse(page.at_css("#speed-engagement ~ div span[data-tip]")["data-tip"])
    expect(dot["title"]).to eq("/post/up")
    expect(dot["rows"].map { |row| row["value"] }).to eq(["4.5 s", "100.0%", "26"])
  end

  it "plots readers' own load time once they've reported enough, saying so" do
    mixpanel_visit(
      at: now,
      pages: ["/post/up"],
      events: Array.new(10) do |index|
        {
          name: "LCP",
          path: "/post/up",
          props: {"metric_value" => 4000 + index * 100}
        }
      end
    )

    get reports_mixpanel_insights_path

    dot = JSON.parse(page.at_css("#speed-engagement ~ div span[data-tip]")["data-tip"])
    expect(dot["rows"].first).to include("value" => "4.7 s", "name" => "Readers' p75 LCP")
    expect(page.at_css("#speed-engagement ~ p").text.squish).to include("LCP reports in Mixpanel")
  end

  it "compares content types by their pages' own reading" do
    get reports_mixpanel_insights_path

    expect(page.css("#content-groups ~ div tbody tr").map do |row|
      row.text.squish
    end.first).to eq("tutorial 1 26 (new) 96.15% 2m 00s 100.0%")
    expect(page.css("#categories ~ div tbody td:first-child").map do |cell|
      cell.text.strip
    end).to eq(["css", "(not set)"])
  end

  it "ranks outbound links with their safety, and the pages readers leave from" do
    mixpanel_visit(at: now, pages: ["/post/up"], events: Array.new(5) do
      {
        name: "contact_link_clicked",
        path: "/post/up",
        props: {"destination" => "https://bad.example.com/"}
      }
    end)
    Google::SafeBrowsing::LinkCheck.create!(
      url: "https://bad.example.com/",
      threat_types: ["SOCIAL_ENGINEERING"]
    )

    get reports_mixpanel_insights_path

    cells = page.css("#outbound-links ~ div table").last.css("tbody td")
    expect(cells.map { |cell| cell.text.squish }).to eq(["https://bad.example.com/ 100.0%", "5", "1", "1", "Flagged"])
    expect(cells.first.at_css("[role=meter]")["aria-valuenow"]).to eq("100.0")
    expect(page.css("#outbound-pages ~ div tbody tr td").map do |cell|
      cell.text.strip
    end).to eq(["/post/up", "5", "27", "18.52%"])
  end

  it "follows the country picked in every figure" do
    visits(3, pages: ["/post/up"], country: "GB")

    get reports_mixpanel_insights_path(country: "GB")

    expect(page.text.squish).to include("Every figure here is for")
    expect(page.at_css("#trend-tab-views").ancestors(".group").first.text.squish).to include("3")
  end

  it "exports each list as CSV" do
    get reports_mixpanel_insights_path(format: :csv, export: "read-through")

    expect(CSV.parse(response.body)).to eq([
      ["Page", "Views", "Measured views", "Read to the end", "Read-through rate", "Reading time per view (s)", "Most stop at"],
      ["/post/dull", "20", "20", "0", "0.0", "4.0", "setup"],
      ["/post/up", "26", "25", "25", "1.0", "120.0", nil]
    ])

    get reports_mixpanel_insights_path(format: :csv, export: "channels")

    expect(CSV.parse(response.body).first(2)).to eq([
      ["Channel", "Sessions", "Visitors", "New visitors", "Returning visitors", "Engagement rate", "Goal sessions"],
      ["search", "25 (new)", "25", "25", "0", "1.0", "0"]
    ])

    get reports_mixpanel_insights_path(format: :csv, export: "sites")

    expect(CSV.parse(response.body)).to eq([["Site", "Sessions", "Engagement rate"], ["reddit.com", "20 (new)", "0.0"],
      ["news.ycombinator.com", "1 (0%)", "0.0"]])
  end

  it "follows new subscribers to a later visit, and charts frustration, preferences, the reading funnel and cohorts" do
    mixpanel_visit(at: now, device_id: "dev-sub", pages: ["/post/up"], events: [
      {name: "newsletter_form_submitted", path: "/post/up"},
      {name: "$mp_rage_click", path: "/post/up"}
    ])
    mixpanel_visit(at: now + 2.days, device_id: "dev-sub", pages: ["/"])

    get reports_mixpanel_insights_path

    tiles = ->(id) {
      page.css("section[aria-labelledby=#{id}] > dl dd > span.font-semibold").map do |value|
        value.text.strip
      end
    }
    expect(tiles.("subscriber-returns")).to eq(["1", "100.0%", "1.0"])
    expect(page.at_css("#subscriber-returns ~ div tbody").text.squish).to include("/post/up")
    expect(tiles.("frustration")).to eq(["0", "1", "0"])
    expect(page.css("select[data-controller=chart-granularity]").map do |select|
      select["name"]
    end).to eq(%w[trend_by frustration_by])
    expect(page.at_css("#preferences").parent.parent.text).to include("Theme picked", "Cookie answer")
    expect(page.at_css("#reading-funnel").parent.parent.text).to include("Subscribed")
    expect(page.at_css("#cohorts")).to be_present
  end

  it "shows an empty state before the first sync" do
    Mixpanel::Event.delete_all
    Mixpanel::Session.delete_all

    get reports_mixpanel_insights_path

    expect(response.body).to include("No Mixpanel events yet.")
  end
end
