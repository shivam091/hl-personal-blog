# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::SiteSearch do
  let(:period) { Period.new(
    {from: "2026-10-06", to: "2026-10-12"},
    today: Date.new(2026, 10, 12)
  ) }

  def searched(term, event, count, at: Time.zone.parse("2026-10-08 10:00"), country: "IN")
    mixpanel_visit(
      at: at,
      pages: ["/search"],
      country: country,
      events: Array.new(count) do
        {
          name: event,
          path: "/search",
          props: {
            "search_term" => term,
            "results_count" => (event == "search_no_results" ? 0 : 4)
          }
        }
      end
    )
  end

  before do
    searched("grid", "view_search_results", 8)
    searched("Grid ", "search_no_results", 2)
    searched("subgrid", "search_no_results", 3)
    searched("flexbox", "view_search_results", 4, country: "GB")
    searched("old", "search_no_results", 9, at: Time.zone.parse("2026-09-01 10:00"))
  end

  subject(:search) { described_class.new(period) }

  it "adds up each term's searches, the visits they came up in, and those that found nothing" do
    expect(search.top_terms.map do |row|
      [row.term, row.searches, row.sessions, row.not_found]
    end).to eq([
      ["grid", 10, 2, 2],
      ["flexbox", 4, 1, 0],
      ["subgrid", 3, 1, 3]
    ])
    expect(search.searches).to eq(17)
    expect(search.not_found_share).to eq(5 / 17.0)
  end

  it "lists terms that found nothing, most often first" do
    expect(search.not_found_terms.map { |row| [row.term, row.not_found] }).to eq([["subgrid", 3], ["grid", 2]])
  end

  it "narrows to a country, and sets terms against the period before once one was stored" do
    expect(described_class.new(period, country: "GB").terms.map(&:term)).to eq(["flexbox"])
    expect(search.previous).not_to be_nil
    expect(search.to_csv.lines.second.chomp).to eq("grid,10 (new),2,2 (new),0.2,3.2")
  end
end
