# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel explore", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  let(:period) { {from: "2026-10-05", to: "2026-10-11"} }
  let(:monday) { Time.zone.parse("2026-10-05 10:00") }

  def page
    Nokogiri::HTML5(response.body)
  end

  def card(id)
    page.at_css("section[aria-labelledby=#{id}]")
  end

  def ticked
    page.css("[data-plot-rows-target=row]").select { |box| box["checked"] }.map do |box|
      JSON.parse(box["value"])
    end
  end

  it "says so before anything has synced" do
    get mixpanel_explore_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No Mixpanel events yet.")
  end

  it "is a 404 for a breakdown it doesn't have" do
    get mixpanel_explore_breakdown_path("weather")

    expect(response).to have_http_status(:not_found)
  end

  context "with stored visits" do
    before do
      mixpanel_visit(
        at: monday,
        device: "desktop",
        country: "US",
        pages: [
          {path: "/post/a", title: "A", seconds: 30},
          "/contact"
        ],
        events: [{name: "share", path: "/post/a"}]
      )
      mixpanel_visit(at: monday + 1.day, device: "mobile", country: "IN", pages: ["/post/a"], source: "search", referring_domain: "www.google.com")
    end

    Mixpanel::Explore::BREAKDOWNS.each_value do |breakdown|
      it "charts and lists #{breakdown.label.downcase}" do
        get mixpanel_explore_breakdown_path(breakdown.key, **period)

        expect(response).to have_http_status(:ok)
        expect(page.at_css("nav[aria-label=Breakdown] [aria-current=page]").text).to eq(breakdown.label)
        expect(card("chart-over-time").at_css("[role=img]")).to be_present
        expect(card("chart-ranking").at_css("figure")).to be_present
        expect(page.css("[data-plot-rows-target=row]")).to be_present
      end
    end

    it "opens on devices, charting the leading rows with the total" do
      get mixpanel_explore_path(**period)

      expect(ticked).to eq([["desktop"], ["mobile"]])
      expect(page.at_css("[data-plot-rows-target=total]")["checked"]).to be_present
      expect(card("chart-over-time").text).to include("Views by device over time")
    end

    it "charts only the rows ticked, and leaves the total off when asked" do
      get mixpanel_explore_breakdown_path("country", **period, plot: [["IN"]].to_json, plot_total: "0")

      expect(ticked).to eq([["IN"]])
      expect(page.at_css("[data-plot-rows-target=total]")["checked"]).to be_nil
      expect(card("chart-ranking").text).to include("IN")
      expect(card("chart-ranking").text).not_to include("US")
    end

    it "sorts the table by a column, keeping the rows charted" do
      plot = [["mobile"]].to_json
      get mixpanel_explore_path(**period, plot: plot, sort: "device", direction: "desc")

      rows = page.css("[data-controller=plot-rows] tbody tr").map do |row|
        row.css("td")[2].text.strip
      end
      expect(rows).to eq(%w[mobile desktop])
      link = page.css("[data-controller=plot-rows] th a").find do |a|
        a.text.include?("Views")
      end["href"]
      expect(Rack::Utils.parse_query(URI(link).query)).to include("plot" => plot)
    end

    it "exports the breakdown's rows under the total" do
      get mixpanel_explore_breakdown_path("page-path", **period, format: :csv)

      csv = CSV.parse(response.body)
      expect(csv.first.first(3)).to eq(["Page path", "Views", "Visitors"])
      expect(csv.drop(1).map { |row| row.first(2) }).to eq([["Total", "3"], ["/post/a", "2"], ["/contact", "1"]])
    end

    it "is a tab of the Mixpanel section" do
      get mixpanel_explore_breakdown_path("event", **period)

      expect(page.at_css("nav[aria-label='Mixpanel reports'] [aria-current=page]").text).to eq("Explore")
    end
  end

  it "charts the period's views from first visits and from returns on the Retention tab" do
    mixpanel_visit(at: monday, device_id: "a", pages: ["/", "/about"])
    mixpanel_visit(at: monday + 1.day, device_id: "a", pages: ["/"])

    get mixpanel_retention_path(**period)

    trend = card("new-returning-trend")
    expect(trend).to be_present
    expect(trend.text).to include("New and returning readers by day", "New", "Returning")
    expect(trend.at_css("[role=img]")["aria-label"]).to eq("Page views per day from first visits and from returning visitors")
  end
end
