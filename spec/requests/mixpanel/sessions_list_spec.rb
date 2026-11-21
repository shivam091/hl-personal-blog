# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel sessions list", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run }
  }

  let(:period) { {from: "2026-11-16", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  def listed
    page.css("tbody[data-session]").map { |row| row["data-session"] }
  end

  def total_cells
    unnumbered_cells(page.at_css("thead tr:last-child")).map do |cell|
      cell.text.squish
    end
  end

  before do
    mixpanel_visit(
      id: "old",
      source: "search",
      at: Time.zone.parse("2026-11-05 10:00"),
      pages: [
        {path: "/post/a", seconds: 30}
      ]
    )
    mixpanel_visit(
      id: "s1",
      device_id: "d1",
      source: "search",
      country: "IN",
      at: Time.zone.parse("2026-11-20 10:00"),
      pages: [{path: "/post/a", seconds: 60}, {path: "/contact", seconds: 20}],
      events: [{name: "contact_form_submitted", path: "/contact"}]
    )
    mixpanel_visit(
      id: "s2",
      device_id: "d1",
      source: "direct",
      country: "US",
      device: "mobile",
      at: Time.zone.parse("2026-11-25 10:00"),
      pages: [{path: "/post/ab", seconds: 40}],
      events: [
        {name: "$mp_rage_click", path: "/post/ab"}
      ]
    )
    mixpanel_visit(
      id: "s3",
      device_id: "d2",
      source: "search",
      country: "IN",
      at: Time.zone.parse("2026-11-28 10:00"),
      pages: [{path: "/post/a", seconds: 0}]
    )
    mixpanel_visit(id: "bot", device_id: "d3", at: Time.zone.parse("2026-11-29 10:00"), pages: ["/"])
    Mixpanel::Session.where(_id: "bot").update_all(bot: true)
  end

  it "totals every matching session, not only those on the page shown, with no change without a comparison" do
    25.times do |index|
      Mixpanel::Session.create!(
        _id: "more-#{index}",
        device_id: "more-#{index}",
        date: Date.new(2026, 11, 18),
        started_at: Time.zone.parse("2026-11-18 09:00"),
        page_views: 1
      )
    end

    get mixpanel_sessions_path(page: 2, compare: "off", **period)

    expect(listed.size).to eq(3)
    expect(total_cells.first).to eq("Total 28 sessions")
    # Columns without a total stay blank, so the rest keep to their own.
    expect(total_cells[1]).to eq("27")
    expect(total_cells[2..4]).to eq(["", "", ""])
    expect(total_cells[5]).to eq("29")
    expect(total_cells[6]).to eq("4s a session")
    expect(total_cells[8]).to eq("1 goal session")
    expect(page.at_css("thead").text).not_to match(/[+−]\d+%|\(new\)/)
  end

  it "shows each total's change from the same search over the period compared with" do
    get mixpanel_sessions_path(source: "search", **period)

    expect(listed).to eq(%w[s3 s1])
    expect(total_cells.first).to eq("Total 2 sessions(+100%)")
    expect(total_cells[5]).to include("3", "+200%")
    # Rows are single visits, so they show no change.
    expect(page.css("tbody[data-session] > tr:first-child").text).not_to include("%")
  end

  it "shows no change when nothing was stored for the period compared with" do
    Mixpanel::Session.where(_id: "old").delete
    Mixpanel::Event.where(session_id: "old").delete_all

    get mixpanel_sessions_path(**period)

    expect(total_cells.first).to eq("Total 3 sessions")
  end

  it "searches by the standard panel, with links from other tables landing as chips" do
    get mixpanel_sessions_path(landing: "/post/a", country: "IN", **period)

    expect(listed).to eq(%w[s3 s1])
    chips = page.css("details summary span.rounded-full").map do |chip|
      chip.text.squish
    end
    india = ApplicationController.helpers.country_label("IN")
    expect(chips).to include("Country: #{india}", "Landed on “/post/a”")
    expect(page.at_css("select[name=country] option[value=IN]").text).to eq(india)
  end

  it "matches a visited page exactly, as the figure linking to it counted, and still reads it sent as page" do
    get mixpanel_sessions_path(visited: "/post/a", **period)
    expect(listed).to eq(%w[s3 s1])

    get mixpanel_sessions_path(page: "/post/a", **period)
    expect(listed).to eq(%w[s3 s1])
    expect(page.at_css("input[name=visited]")["value"]).to eq("/post/a")
  end

  it "pages through a search on a visited page without taking the page number for a path" do
    25.times do |index|
      Mixpanel::Session.create!(
        _id: "more-#{index}",
        device_id: "more-#{index}",
        date: Date.new(2026, 11, 18),
        started_at: Time.zone.parse("2026-11-18 09:00"),
        pages: [{"path" => "/post/a"}],
        page_views: 1
      )
    end

    get mixpanel_sessions_path(visited: "/post/a", page: 2, **period)

    expect(listed.size).to eq(2)
    expect(page.at_css("input[name=visited]")["value"]).to eq("/post/a")
  end

  it "keeps bots out unless asked for" do
    get mixpanel_sessions_path(**period)
    expect(listed).not_to include("bot")

    get mixpanel_sessions_path(bots: "1", **period)
    expect(listed).to include("bot")
  end

  it "narrows by tab, with counts, and still reads the old checkbox links" do
    get mixpanel_sessions_path(**period)
    tabs = page.css("nav[aria-label='Filter sessions'] a").map do |tab|
      tab.text.squish
    end
    expect(tabs).to eq(["All 3", "Reached a goal 1", "Had trouble 1", "Returning 1"])

    get mixpanel_sessions_path(show: "issues", **period)
    expect(listed).to eq(%w[s2])

    get mixpanel_sessions_path(converted: "1", **period)
    expect(listed).to eq(%w[s1])
    expect(page.at_css("nav[aria-label='Filter sessions'] a[aria-current=page]").text).to include("Reached a goal")

    get mixpanel_sessions_path(returning: "1", goal: "contact", **period)
    expect(listed).to be_empty
  end
end
