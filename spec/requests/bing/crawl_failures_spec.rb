# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing crawl failures", type: :request do
  let(:card) {
    Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=crawl-failures]")
  }

  # The model is read-only, so creating through it would raise.
  def record(url, at, status: 404)
    Bing::CrawlFailure.collection.insert_one(url: url, status: status, referrer: nil, at: at)
  end

  it "lists the addresses that failed on Bing's day, midnight to midnight Pacific" do
    record("https://example.com/before", Time.utc(2026, 12, 25, 7, 59))
    record("https://example.com/first", Time.utc(2026, 12, 25, 8, 0))
    record("https://example.com/last", Time.utc(2026, 12, 26, 7, 59), status: 500)
    record("https://example.com/after", Time.utc(2026, 12, 26, 8, 0))
    Bing::CrawlStat.create!(date: Date.new(2026, 12, 25), crawl_errors: 2)

    get bing_crawl_failure_path("2026-12-25")

    rows = card.css("tbody tr").map do |row|
      row.css("td").first(2).map { |cell| cell.text.squish }
    end
    expect(rows).to eq([["https://example.com/last", "500"], ["https://example.com/first", "404"]])
    expect(card.text.squish).to include("Bing counted 2 crawl errors on this day.")
  end

  it "says a day before the first record may not have been recorded" do
    record("https://example.com/gone", Time.utc(2026, 12, 28, 12))

    get bing_crawl_failure_path("2026-12-25")

    expect(card.text).to include("may be from before it kept them")
  end

  it "goes back to the crawl page for something that isn't a date" do
    get bing_crawl_failure_path("nonsense")

    expect(response).to redirect_to(bing_crawl_path)
  end
end
