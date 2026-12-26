# encoding: UTF-8

require "rails_helper"

RSpec.describe "Screen layouts", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  let(:keys) { DashboardLayout.current.items.map(&:key) }

  def page
    Nokogiri::HTML5(response.body)
  end

  def cards
    page.css("main .grid > div > section").map do |card|
      card["aria-labelledby"]
    end
  end

  it "lists the dashboard before the lists, and opens a dialog for each" do
    get screen_layouts_path
    expect(page.css("main h2").first.text.squish).to eq("Dashboard")

    ScreenLayout.keys.each do |key|
      get edit_screen_layout_path(key)
      expect(response).to have_http_status(:ok), key
    end
    get edit_screen_layout_path("nothing")
    expect(response).to have_http_status(:not_found)
  end

  it "shows the dashboard's cards in the order chosen, until reset" do
    get root_path
    expect(page.at_css("a[href='#{edit_screen_layout_path("dashboard")}']")).to be_present
    expect(cards).to include("search", "data-freshness")

    patch screen_layout_path("dashboard"), params: {
      shown: %w[content search],
      hidden: keys - %w[content search]
    }
    get root_path
    expect(cards).to eq(%w[content search])

    delete screen_layout_path("dashboard")
    get root_path
    expect(cards).to include("search", "data-freshness")
  end

  it "opens the dashboard on its own period, which links to and from other pages keep" do
    patch screen_layout_path("dashboard"), params: {
      shown: keys,
      period: "7",
      compare: "previous",
      exclude: ""
    }

    get root_path
    expect(page.at_css("section[aria-labelledby=content] a[href^='#{reports_content_path}']")["href"]).to eq(reports_content_path(from: "2026-10-05", to: "2026-10-11"))

    get root_path(from: "2026-09-14", to: "2026-10-11")
    expect(page.at_css("section[aria-labelledby=content] a[href^='#{reports_content_path}']")["href"]).to eq(reports_content_path)
  end

  it "says so when every card is hidden" do
    patch screen_layout_path("dashboard"), params: {hidden: keys}
    get root_path

    expect(cards).to be_empty
    expect(page.text).to include("Every card is hidden")
  end
end
