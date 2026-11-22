# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel search, issues, web vitals and events totals", type: :request do
  around { |example| travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run } }

  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  # A change is stacked under its figure, so the two are read apart.
  def cells(row)
    unnumbered_cells(row).map { |cell| cell.xpath(".//text()").map(&:text).join(" ").squish }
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

  def search(term, results: nil) = {name: (results ? "view_search_results" : "search_no_results"), path: "/a", props: {"search_term" => term, "results_count" => results}.compact}

  def rage(path) = {name: "$mp_rage_click", path: path, props: {"element" => "button"}}

  def lcp(value, rating = "good") = {name: "LCP", path: "/a", props: {"metric_value" => value, "metric_rating" => rating}}

  before do
    # This period: one reader on two visits and another on one, so sessions and visitors can't be summed by row.
    mixpanel_visit(at: Time.zone.parse("2026-11-10 10:00"), device_id: "dev-a", pages: ["/a"],
      events: [search("flexbox", results: 3), search("grid"), rage("/a"), lcp(2000), lcp(2400), lcp(3000, "needs-improvement")])
    mixpanel_visit(at: Time.zone.parse("2026-11-20 10:00"), device_id: "dev-b", pages: ["/a"], events: [search("flexbox", results: 5), rage("/a")])
    mixpanel_visit(at: Time.zone.parse("2026-11-25 10:00"), device_id: "dev-b", pages: ["/a", "/b"],
      events: [search("grid"), rage("/b"), {name: "INP", path: "/b", props: {"metric_value" => 100, "metric_rating" => "good"}}])
    # The period before.
    mixpanel_visit(at: Time.zone.parse("2026-10-15 10:00"), device_id: "dev-c", pages: ["/a"],
      events: [search("flexbox", results: 2), rage("/a"), lcp(1000), lcp(1000), lcp(1000)])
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
      rage = page.css("tbody tr").find { |item| item.text.include?("$mp_rage_click") }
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

      expect(cells(total_row("property-path"))).to eq(["Total", "3 (+200%)"])
      expect(cells(row("property-path", "/a"))).to eq(["/a", "2 (+100%)"])
      expect(cells(row("property-path", "/b"))).to eq(["/b", "1 (new)"])
    end
  end
end
