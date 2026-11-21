# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel visitors list", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run }
  }

  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  def total_row
    page.at_css("thead tr:nth-child(2)")
  end

  def visitor_rows
    page.css("tbody tr")
  end

  def cells(row)
    unnumbered_cells(row).map { |cell| cell.text.squish }
  end

  before do
    mixpanel_visit(
      at: Time.zone.parse("2026-11-10 10:00"),
      device_id: "aaa111",
      pages: [
        {path: "/a", seconds: 30},
        "/b"
      ],
      country: "IN"
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-11-20 10:00"),
      device_id: "aaa111",
      pages: [
        {path: "/c", seconds: 30}
      ],
      country: "IN"
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-11-25 10:00"),
      device_id: "bbb222",
      pages: ["/a"],
      country: "US",
      device: "mobile",
      events: [{name: "contact_form_submitted", path: "/a"}]
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-10-15 10:00"),
      device_id: "ccc333",
      pages: [
        {path: "/a", seconds: 20}
      ],
      country: "IN"
    )
  end

  it "totals every matching visitor under the column names, with its change from the period before" do
    get mixpanel_visitors_path(per_page: 25, **period)

    expect(response).to have_http_status(:ok)
    expect(visitor_rows.size).to eq(2)
    total = cells(total_row)
    expect(total[0]).to include("Total", "2 visitors", "+100%")
    expect(total[1]).to include("3", "+200%")
    expect(total[2]).to include("4", "+300%")
    expect(total[3]).to include("1m", "+200%")
    # Rows are single visitors, so they carry no change.
    expect(visitor_rows.map(&:text).join).not_to include("%")
  end

  it "shows no change once comparing is turned off" do
    get mixpanel_visitors_path(**period, compare: "off")
    expect(cells(total_row)[0]).to include("2 visitors")
    expect(total_row.text).not_to include("%")
  end

  it "leaves the change out when nothing was stored for the period compared with" do
    get mixpanel_visitors_path(from: "2026-10-01", to: "2026-10-31")

    expect(cells(total_row)[0]).to include("1 visitor")
    expect(total_row.text).not_to include("new", "%")
  end

  it "searches with the standard panel, the total following the search" do
    get mixpanel_visitors_path(country: "US", **period)

    expect(page.at_css("details form select[name='country']")).to be_present
    expect(visitor_rows.size).to eq(1)
    expect(visitor_rows.first.text).to include("bbb222")
    expect(cells(total_row)[0]).to include("1 visitor")
    # Nobody from the US came the period before.
    expect(cells(total_row)[1]).to include("new")

    get mixpanel_visitors_path(goal: "yes", **period)
    expect(visitor_rows.map { |row| row.text }).to contain_exactly(include("bbb222"))

    get mixpanel_visitors_path(q: "AAA", device: "desktop", **period)
    expect(visitor_rows.map { |row| row.text }).to contain_exactly(include("aaa111"))

    get mixpanel_visitors_path(subscriber: "yes", **period)
    expect(page.text).to include("No visitors match.")
  end

  it "sorts by the chosen column with the standard headers" do
    get mixpanel_visitors_path(sort: "sessions", direction: "asc", **period)

    expect(visitor_rows.map { |row| cells(row).first }).to eq(%w[bbb222 aaa111])
    expect(page.at_css("th[aria-sort='ascending']").text).to include("Visits")

    get mixpanel_visitors_path(**period)
    expect(page.at_css("th[aria-sort='descending']").text).to include("Last seen")
  end
end
