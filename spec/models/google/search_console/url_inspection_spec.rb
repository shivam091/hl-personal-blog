# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::UrlInspection do
  it "goes with its sitemap page" do
    page = SitemapPage.create!(
      url: "https://example.com/a",
      last_modified_at: Time.utc(2026, 10, 1)
    )
    described_class.create!(sitemap_page: page, verdict: "PASS")

    expect { page.destroy }.to change(described_class, :count).by(-1)
  end

  it "spots Google indexing another URL in the page's place" do
    expect(described_class.new(
      google_canonical: "https://example.com/b",
      user_canonical: "https://example.com/a"
    )).to be_canonical_mismatch
    expect(described_class.new(
      google_canonical: "https://example.com/a",
      user_canonical: "https://example.com/a"
    )).not_to be_canonical_mismatch
    expect(described_class.new(google_canonical: "https://example.com/a")).not_to be_canonical_mismatch
  end
end
