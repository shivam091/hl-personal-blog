# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel conversions, retention and interactions totals", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run }
  }

  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }
  let(:share) {
    {
      name: "share",
      path: "/post/a",
      props: {"event_label" => "X", "method" => "social"}
    }
  }
  let(:seen) {
    {
      name: "newsletter_form_seen",
      path: "/post/a",
      props: {"form_source" => "footer"}
    }
  }
  let(:sent) {
    {
      name: "newsletter_form_submitted",
      path: "/post/a",
      props: {"form_source" => "footer"}
    }
  }
  let(:error) {
    {
      name: "newsletter_form_error",
      path: "/post/a",
      props: {"error_message" => "Bad email"}
    }
  }

  before do
    mixpanel_visit(
      at: Time.zone.parse("2026-10-10 10:00"),
      pages: ["/post/a"],
      source: "search",
      events: [
        share,
        seen,
        sent,
        {name: "page_not_found", path: "/post/a", props: {"path" => "/gone"}}
      ]
    )
    mixpanel_visit(
      at: Time.zone.parse("2026-11-10 10:00"),
      pages: ["/post/a", "/post/b"],
      source: "search",
      events: [share, share, seen, sent]
    )
    mixpanel_visit(at: Time.zone.parse("2026-11-12 10:00"), pages: ["/post/a"], source: "direct", events: [share, seen, error])
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def card(id)
    page.at_css("section[aria-labelledby='#{id}']")
  end

  # A figure and its change are separate elements, so their text is joined with a space to be read apart.
  def cells(row, selector)
    row.css(selector).map do |cell|
      cell.xpath(".//text()").map(&:text).join(" ").squish
    end
  end

  def total_row(table)
    cells(table.css("thead tr")[1], "th, td")
  end

  def rows(table)
    table.css("tbody tr").map { |row| cells(row, "td") }
  end

  it "totals what visits achieved by distinct sessions and visitors, with changes in the rows and the total" do
    get mixpanel_conversions_path(**period)

    table = card("goals").at_css("table")
    expect(total_row(table)).to eq(["Total", "2 (+100%)", "2 (+100%)"])
    expect(rows(table)).to include(["Shared a page", "2 (+100%)", "2 (+100%)"], ["Subscribed to the newsletter", "1 (0%)", "1 (0%)"])
  end

  it "totals where a form works and its errors over every source, the rate worked out from the totals" do
    get mixpanel_conversions_path(**period)

    where, errors = card("newsletter-where").css("table")
    expect(total_row(where)).to eq(["Total", "2 (+100%)", "1 (0%)", "50.0% (−50%)"])
    expect(rows(where)).to eq([["Footer", "2 (+100%)", "1 (0%)", "50.0% (−50%)"]])
    expect(total_row(errors)).to eq(["Total", "1 (new)"])
    expect(rows(errors)).to eq([["Bad email", "1 (new)"]])
  end

  it "doesn't count a sign-up that only failed" do
    id = mixpanel_visit(at: Time.zone.parse("2026-11-20 10:00"), pages: ["/post/a"], events: [seen, sent, error])

    expect(Mixpanel::Session.find(id).conversions).to be_empty
  end

  it "totals the goal breakdowns over the sessions of the sources that converted, and the pages a subscriber read by their visits" do
    get mixpanel_conversions_path(**period)

    # The direct visit only shared, which is no goal, so its session stays out of the total as it does the rows.
    expect(total_row(card("goal-sources").at_css("table")).values_at(0, 1, 5)).to eq(["Total", "1 (0%)", "1 (0%)"])
    expect(rows(card("goal-sources").at_css("table")).map(&:first)).to eq(["search"])
    expect(total_row(card("subscriber-reads").at_css("table"))).to eq(["Total", "1 (0%)"])
    expect(rows(card("subscriber-reads").at_css("table")).map(&:last)).to eq(["1 (0%)", "1 (new)"])
  end

  it "totals new and returning visits" do
    get mixpanel_retention_path(**period)

    table = card("new-returning").at_css("table")
    expect(total_row(table)).to eq(["Total", "2 (+100%)", "100.0% (0%)", "1 (0%)"])
    expect(rows(table).last).to eq(["First visits", "2 (+100%)", "100.0% (0%)", "1 (0%)"])
  end

  it "totals each counted interaction's times and distinct sessions, with changes" do
    get mixpanel_interactions_path(**period)

    table = card("shares").at_css("table")
    expect(total_row(table)).to eq(["Total", "3 (+200%)", "2 (+100%)"])
    expect(rows(table)).to eq([["X · social", "3 (+200%)", "2 (+100%)"]])
  end

  it "shows totals without changes when comparing is off" do
    get mixpanel_interactions_path(**period, compare: "off")

    expect(total_row(card("shares").at_css("table"))).to eq(["Total", "3", "2"])
  end
end
