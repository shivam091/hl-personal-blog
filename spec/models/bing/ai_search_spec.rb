# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::AiSearch do
  around { |example| travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run } }

  let(:period) { Period.new({from: "2026-12-05", to: "2026-12-18"}) }
  let(:ai) { described_class.new(period) }

  def session(id, **attributes)
    Mixpanel::Session.create!(_id: id, device_id: id, date: Date.new(2026, 12, 3), **attributes)
  end

  it "reads the upload overlapping the period most, newest on a tie" do
    Bing::AiCitation.replace("pages", Date.new(2026, 11, 1), Date.new(2026, 11, 30), [{label: "https://blog.example.com/old", citations: 1}])
    Bing::AiCitation.replace("pages", Date.new(2026, 12, 1), Date.new(2026, 12, 14), [{label: "https://blog.example.com/a", citations: 1}])
    Bing::AiCitation.replace("pages", Date.new(2026, 12, 15), Date.new(2026, 12, 31), [{label: "https://blog.example.com/b", citations: 1}])

    expect(ai.pages_span).to have_attributes(from: Date.new(2026, 12, 1), to: Date.new(2026, 12, 14))
  end

  it "sets each cited page beside Bing's clicks and Copilot's visits over the upload's own days" do
    Bing::AiCitation.replace("pages", Date.new(2026, 12, 1), Date.new(2026, 12, 14),
      [{label: "https://blog.example.com/a", citations: 12}, {label: "https://blog.example.com/b", citations: 30}])
    Bing::Stat.create!(report: "page", date: Date.new(2026, 12, 4), page: "https://blog.example.com/a", page_path: "/a", clicks: 5, impressions: 50)
    Bing::Stat.create!(report: "page", date: Date.new(2026, 12, 18), page: "https://blog.example.com/a", page_path: "/a", clicks: 9, impressions: 90)
    session("copilot", referring_domain: "copilot.microsoft.com", landing_path: "/b")
    session("chatgpt", referring_domain: "chatgpt.com", landing_path: "/b")

    rows = ai.cited_pages

    expect(rows.map(&:page_path)).to eq(["/b", "/a"])
    expect(rows.first).to have_attributes(citations: 30, clicks: 0, visits: 1)
    expect(rows.last).to have_attributes(citations: 12, clicks: 5, impressions: 50, visits: 0)
  end

  it "marks a grounding query Bing search doesn't rank the blog for" do
    Bing::AiCitation.replace("queries", Date.new(2026, 12, 1), Date.new(2026, 12, 14),
      [{label: "CSS Grid", citations: 4, citation_share: 0.5}, {label: "css subgrid", citations: 2, citation_share: 0.9}])
    Bing::Stat.create!(report: "query", date: Date.new(2026, 12, 4), query: "css grid", clicks: 2, impressions: 20, position: 6.0)

    rows = ai.grounding_queries.index_by(&:label)

    expect(rows["CSS Grid"]).to have_attributes(clicks: 2, position: 6.0)
    expect(rows["css subgrid"].position).to be_nil
  end

  it "leaves days without an upload blank rather than none" do
    Bing::AiDay.create!(date: Date.new(2026, 12, 6), citations: 7)

    expect(ai.daily_citations.first(3)).to eq([nil, 7, nil])
    expect(ai.citations).to eq(7)
    expect(described_class.new(Period.new({from: "2026-12-10", to: "2026-12-12"})).citations).to be_nil
  end
end
