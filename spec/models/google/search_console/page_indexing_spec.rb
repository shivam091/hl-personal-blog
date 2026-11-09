# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::PageIndexing do
  let(:sitemap) { "https://blog.example.com/sitemap.xml" }

  def page(path, verdict:, inspected_at:, sitemaps: [], coverage: nil)
    sitemap_page = SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: Time.zone.local(2026, 9, 1)
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: sitemap_page,
      verdict: verdict,
      coverage_state: coverage,
      inspected_at: inspected_at,
      sitemaps: sitemaps
    )
  end

  def indexing(params = {})
    described_class.new(params)
  end

  before do
    page("/in", verdict: "PASS", inspected_at: Time.zone.local(2026, 10, 9, 8), sitemaps: [sitemap])
    page("/out", verdict: "NEUTRAL", coverage: "Crawled - currently not indexed", inspected_at: Time.zone.local(2026, 10, 7, 12))
  end

  it "counts each page as its latest inspection found it" do
    expect([indexing.indexed, indexing.not_indexed]).to eq([1, 1])
  end

  it "narrows to submitted, unsubmitted or one sitemap's pages" do
    expect([indexing(indexing_pages: "submitted").indexed, indexing(indexing_pages: "submitted").not_indexed]).to eq([1, 0])
    expect([indexing(indexing_pages: "unsubmitted").indexed, indexing(indexing_pages: "unsubmitted").not_indexed]).to eq([0, 1])
    expect([indexing(indexing_pages: sitemap).indexed, indexing(indexing_pages: sitemap).not_indexed]).to eq([1, 0])
    expect(indexing(indexing_pages: "https://elsewhere.example.com/x.xml").pages).to eq("all")
  end

  it "says why pages aren't indexed" do
    expect(indexing.reasons.map(&:to_h)).to eq([
      {coverage_state: "Crawled - currently not indexed", count: 1}
    ])
  end
end
