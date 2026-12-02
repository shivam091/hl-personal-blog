# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::UrlStanding do
  let(:now) { Time.utc(2026, 12, 31, 12) }

  def status(path, state, crawled_at = nil)
    page = SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    Seznam::UrlStatus.create!(
      sitemap_page: page,
      url: page.url,
      state: state,
      last_crawled_at: crawled_at
    )
  end

  before do
    status("/", "indexed", now - 2.hours)
    status("/post/a", "indexed", now - 3.days)
    status("/post/b", "crawled", now - 10.days)
    status("/tag/css", "crawled", now - 40.days)
    status("/tag/js", "unknown")
  end

  subject(:standing) { described_class.new(Seznam::UrlStatus.all, now: now) }

  it "counts the states, most first" do
    expect(standing.states).to eq("crawled" => 2, "indexed" => 2, "unknown" => 1)
    expect(standing.total).to eq(5)
  end

  it "bands the pages by how long ago they were crawled, keeping empty bands" do
    expect(standing.crawl_ages).to eq(
      "Within a day" => 1,
      "2–7 days" => 1,
      "8–30 days" => 1,
      "Over 30 days" => 1,
      "Never crawled" => 1
    )
  end
end
