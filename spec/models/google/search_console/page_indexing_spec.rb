# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::PageIndexing do
  let(:sitemap) { "https://blog.example.com/sitemap.xml" }

  def page(path, verdict:, sitemaps: [], coverage: nil)
    crawled = CrawledPage.create!(url: "https://blog.example.com#{path}", last_modified_at: Time.zone.local(2026, 9, 1))
    Google::SearchConsole::UrlInspection.create!(crawled_page: crawled, verdict: verdict, coverage_state: coverage, sitemaps: sitemaps)
  end

  before do
    page("/in", verdict: "PASS", sitemaps: [sitemap])
    page("/out", verdict: "NEUTRAL", coverage: "Crawled - currently not indexed")
  end

  it "counts pages by their latest verdict" do
    indexing = described_class.new

    expect([indexing.indexed, indexing.not_indexed]).to eq([1, 1])
  end

  it "narrows to submitted, unsubmitted or one sitemap's pages" do
    counts = ->(pages) { described_class.new(indexing_pages: pages).then { |indexing| [indexing.indexed, indexing.not_indexed] } }

    expect(counts.("submitted")).to eq([1, 0])
    expect(counts.("unsubmitted")).to eq([0, 1])
    expect(counts.(sitemap)).to eq([1, 0])
    expect(described_class.new(indexing_pages: "https://elsewhere.example.com/x.xml").pages).to eq("all")
  end

  it "says why pages aren't indexed" do
    expect(described_class.new.reasons.map(&:to_h)).to eq([{coverage_state: "Crawled - currently not indexed", count: 1}])
  end
end
