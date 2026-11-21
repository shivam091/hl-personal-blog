# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel overview and pages totals", type: :request do
  around { |example| travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run } }

  # November against the 30 days before it, the comparison picked by default.
  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  def card(id)
    page.at_css("section[aria-labelledby='#{id}']")
  end

  # A figure and its change are separate elements, read apart as they're shown.
  def cells(row)
    unnumbered_cells(row).map { |cell| cell.xpath(".//text()").map(&:text).join(" ").squish }
  end

  def total_row(id)
    cells(card(id).css("thead tr")[1])
  end

  def body_row(id, name)
    cells(card(id).css("tbody tr").find { |row| unnumbered_cells(row).first.text.include?(name) })
  end

  def visit_on(day, pages, **options)
    mixpanel_visit(at: Time.zone.parse("2026-#{day} 10:00"), pages: pages, **options)
  end

  context "with November and the period before it stored" do
    before do
      visit_on("11-10", [{path: "/post/grid", seconds: 70, scroll: 80}, "/contact"], device_id: "a",
        events: [{name: "contact_form_submitted", path: "/contact"}])
      visit_on("11-12", [{path: "/post/grid", seconds: 30, scroll: 100}], device_id: "a")
      visit_on("11-14", ["/about"], device_id: "b", country: "US")
      visit_on("10-15", [{path: "/post/grid", seconds: 20, scroll: 50}], device_id: "c")
    end

    it "totals the overview's tables and shows each figure's change" do
      get mixpanel_overview_path(**period)

      expect(total_row("sources").first(2)).to eq(["Total", "3 (+200%)"])
      expect(total_row("countries").first(2)).to eq(["Total", "3 (+200%)"])
      expect(body_row("countries", "US")[1]).to eq("1 (new)")
      expect(total_row("devices").first(2)).to eq(["Total", "3 (+200%)"])
      # Sessions that did anything, each counted once, against none before.
      expect(total_row("conversions")).to eq(["Total", "1 (new)", "1 (new)", "33.3% (new)"])
      expect(body_row("conversions", "Sent a message")[1]).to eq("1 (new)")
      # Every visit that went past one page.
      expect(total_row("paths")).to eq(["Total", "1 (new)"])
    end

    it "totals the pages over every page, a visitor of several counted once" do
      get mixpanel_pages_path(**period)

      expect(total_row("pages")).to eq(["Total", "4 (+300%)", "2 (+100%)", "3 (+200%)", "75.0% (−25%)", "50s (+150%)", "90% (+80%)", "50.0% (new)"])
      expect(body_row("pages", "/post/grid").first(3)).to include("2 (+100%)", "1 (0%)")
      expect(total_row("drop-off")[1]).to eq("2 (+100%)")
      expect(total_row("landing").first(2)).to eq(["Total", "3 (+200%)"])
      expect(total_row("exits").first(2)).to eq(["Total", "3 (+200%)"])
    end

    it "opens each page onto the sessions that visited it, or that began on it" do
      get mixpanel_pages_path(**period)

      hrefs = %w[pages landing].map { |id| card(id).css("a[href*='/mixpanel/sessions?']").map { |link| Rack::Utils.parse_query(URI(link["href"]).query) } }
      expect(hrefs.first).to include(a_hash_including("visited" => "/post/grid"))
      expect(hrefs.last).to include(a_hash_including("landing" => "/post/grid"))
    end

    it "narrows the pages to those whose path matches the search, the total with them" do
      get mixpanel_pages_path(q: "GRID", **period)

      expect(page.css("details summary").map { |summary| summary.text.squish }.join(" ")).to include("Page contains “GRID”")
      expect(card("pages").css("tbody tr").size).to eq(1)
      expect(total_row("pages").first(3)).to eq(["Total", "2 (+100%)", "1 (0%)"])
      expect(total_row("landing").first(2)).to eq(["Total", "2 (+100%)"])
    end

    it "says so when no page matches" do
      get mixpanel_pages_path(q: "nothing-like-it", **period)

      expect(page.text).to include("No page matches")
    end

    it "shows no change without a comparison" do
      get mixpanel_pages_path(compare: "off", **period)

      expect(total_row("pages").first(3)).to eq(["Total", "4", "2"])
    end
  end

  context "with nothing stored before the period" do
    before { visit_on("11-10", ["/post/grid"], device_id: "a") }

    it "totals without marking everything new" do
      get mixpanel_overview_path(**period)

      expect(total_row("sources").first(2)).to eq(["Total", "1"])
    end
  end
end
