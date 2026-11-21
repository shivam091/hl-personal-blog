# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel search, issues, web vitals and events totals", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run }
  }

  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  # A change is stacked under its figure, so the two are read apart.
  def cells(row)
    unnumbered_cells(row).map do |cell|
      cell.xpath(".//text()").map(&:text).join(" ").squish
    end
  end

  def card(id)
    page.at_css("section[aria-labelledby='#{id}']")
  end

  def total_row(id)
    card(id).at_css("thead tr:nth-child(2)")
  end

  def rows(id)
    card(id).css("tbody tr")
  end

  def row(card, text)
    rows(card).find { |item| item.text.include?(text) }
  end

  def search(term, results: nil) = {
    name: (results ? "view_search_results" : "search_no_results"),
    path: "/a",
    props: {"search_term" => term, "results_count" => results}.compact
  }

  def rage(path) = {
    name: "$mp_rage_click",
    path: path,
    props: {"element" => "button"}
  }

  def lcp(value, rating = "good") = {
    name: "LCP",
    path: "/a",
    props: {"metric_value" => value, "metric_rating" => rating}
  }

  before do
    # One reader comes twice, so sessions and visitors can't be summed by row.
    mixpanel_visit(
      at: Time.zone.parse("2026-11-10 10:00"),
      device_id: "dev-a",
      pages: ["/a"],
      events: [search("flexbox", results: 3), search("grid"), rage("/a"), lcp(2000), lcp(2400), lcp(3000, "needs-improvement")]
    )
    mixpanel_visit(at: Time.zone.parse("2026-11-20 10:00"), device_id: "dev-b", pages: ["/a"], events: [search("flexbox", results: 5), rage("/a")])
    mixpanel_visit(
      at: Time.zone.parse("2026-11-25 10:00"),
      device_id: "dev-b",
      pages: ["/a", "/b"],
      events: [
        search("grid"),
        rage("/b"),
        {
          name: "INP",
          path: "/b",
          props: {"metric_value" => 100, "metric_rating" => "good"}
        }
      ]
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-10-15 10:00"),
      device_id: "dev-c",
      pages: ["/a"],
      events: [search("flexbox", results: 2), rage("/a"), lcp(1000), lcp(1000), lcp(1000)]
    )
  end

  describe "search" do
    it "totals every search under the column names, counting a session once, with changes in rows and total" do
      get mixpanel_search_path(**period)

      expect(response).to have_http_status(:ok)
      total = cells(total_row("terms"))
      expect(total[0]).to eq("Total")
      expect(total[1]).to include("4", "(+300%)")
      # Three sessions searched, though the terms' sessions add to four.
      expect(total[2]).to include("3", "(+200%)")
      expect(total[3]).to include("4.0", "(+100%)")
      expect(total[4]).to include("50.0%", "(new)")
      expect(cells(row("terms", "flexbox"))[1]).to include("2", "(+100%)")
      expect(cells(row("terms", "grid"))[1]).to include("2", "(new)")

      expect(cells(total_row("not-found"))).to eq(["Total", "2 (new)"])
      expect(cells(row("not-found", "grid"))[1]).to include("2", "(new)")
    end

    it "shows the totals without changes when nothing was stored for the period compared with" do
      get mixpanel_search_path(from: "2026-10-01", to: "2026-10-31")

      expect(cells(total_row("terms"))[1]).to eq("1")
      expect(card("terms").text).not_to include("(new)", "%)")
    end
  end

  it "totals each kind of issue, counting a visitor once, with changes in rows and total" do
    get mixpanel_issues_path(**period)

    total = cells(total_row("rage-click"))
    expect(total[0]).to eq("Total")
    expect(total[2]).to include("3", "(+200%)")
    # Two readers, though the rows' visitors add to three.
    expect(total[3]).to include("2", "(+100%)")
    expect(cells(row("rage-click", "/b"))[2]).to include("1", "(new)")
    expect(cells(rows("rage-click").first)[2..3]).to eq(["2 (+100%)", "2 (+100%)"])
  end

  it "totals the readings and takes the p75 of every device and page together, with changes" do
    get mixpanel_web_vitals_path(**period)

    ratings = cells(total_row("ratings"))
    expect(ratings[1]).to include("4", "(+33.3%)")
    expect(ratings[2..]).to all(be_empty)
    expect(cells(row("ratings", "LCP"))[1]).to include("3", "(0%)")
    expect(cells(row("ratings", "LCP"))[2]).to include("66.7%")

    devices = cells(total_row("devices"))
    expect(devices[0]).to eq("All devices")
    expect(devices[1]).to include("3,000 ms", "(+200%)")
    expect(devices[2]).to include("100 ms", "(new)")
    expect(cells(row("devices", "Desktop"))[1]).to include("3,000 ms", "(+200%)")

    expect(cells(total_row("pages-lcp"))).to eq(["All pages", "3 (0%)", "3,000 ms (+200%)"])
    expect(cells(rows("pages-lcp").first)[2]).to include("3,000 ms", "(+200%)")
  end

  describe "events" do
    it "totals every event, counting a session and visitor once, with changes in rows and total" do
      get mixpanel_events_path(**period)

      total = cells(page.at_css("thead tr:nth-child(2)"))
      expect(total[0]).to eq("Total")
      expect(total[2]).to include("3", "(+200%)")
      expect(total[3]).to include("2", "(+100%)")
      rage = page.css("tbody tr").find do |item|
        item.text.include?("$mp_rage_click")
      end
      expect(cells(rage)[1..3]).to eq(["3 (+200%)", "3 (+200%)", "2 (+100%)"])
    end

    it "searches with the standard panel, the total following the search" do
      get mixpanel_events_path(q: "RAGE", **period)

      expect(page.at_css("details form input[name='q']")["value"]).to eq("RAGE")
      expect(page.css("tbody tr").size).to eq(1)
      expect(cells(page.at_css("thead tr:nth-child(2)"))).to eq(["Total", "3 (+200%)", "3 (+200%)", "2 (+100%)", "1.0 (0%)"])

      get mixpanel_events_path(q: "nothing-like-it", **period)
      expect(page.text).to include("No events match.")
    end

    it "totals an event's property values over every event of the name, with changes" do
      get mixpanel_event_path("$mp_rage_click", **period)

      path = page.at_css("#property-panel-path")
      expect(cells(path.at_css("thead tr:nth-child(2)"))).to eq(["Total", "3 (+200%)", ""])
      expect(path.css("tbody tr").map { |row| cells(row) }).to eq([["/a", "2 (+100%)", "66.7%"], ["/b", "1 (new)", "33.3%"]])
    end

    it "opens on the property in the link, or the first when the period doesn't have it" do
      opened = lambda do |**params|
        get mixpanel_event_path("LCP", **period, **params)
        [page.at_css("[role=tab][aria-selected=true]")["data-field"], page.at_css("#property-picker option[selected]")["value"],
         page.css("[role=tabpanel]:not([hidden])").map { |panel| panel["id"] }]
      end

      expect(opened.call).to eq(["metric_rating", "metric_rating", ["property-panel-metric_rating"]])
      expect(opened.call(property: "metric_value")).to eq(["metric_value", "metric_value", ["property-panel-metric_value"]])
      expect(opened.call(property: "path")).to eq(opened.call)
    end

    it "lists what's the same on every event once, rather than as a choice" do
      get mixpanel_event_path("$mp_rage_click", **period)

      expect(page.css("[role=tab]").map { |tab| tab["data-field"] }).not_to include("element")
      expect(card("properties").css("dl > div").map { |item| item.text.squish }).to include("element button")
    end

    it "lists an event's properties plainly when it has nothing to choose between" do
      get mixpanel_event_path("INP", **period)

      expect(page.css("[role=tab]")).to be_empty
      expect(card("properties").css("dt").map(&:text)).to include("metric_value", "metric_rating", "path")
    end

    it "sums up a figure of many values by its spread, against the period before" do
      mixpanel_visit(
        at: Time.zone.parse("2026-11-26 10:00"),
        device_id: "dev-d",
        pages: ["/a"],
        events: (1..12).map do |step|
          lcp(step * 1000)
        end
      )

      get mixpanel_event_path("LCP", **period, property: "metric_value")

      expect(page.css("#property-panel-metric_value tbody tr").map do |row|
        cells(row)
      end).to eq([
        ["Median", "5,000 ms (+400%)"], ["75th percentile", "9,000 ms (+800%)"], ["Highest", "12,000 ms (+1100%)"], ["Events with a value", "15 of 15"]
      ])
    end
  end
end
