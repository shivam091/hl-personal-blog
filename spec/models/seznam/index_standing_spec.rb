# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::IndexStanding do
  let(:standing) { described_class.new }

  def status(path, state, **page)
    sitemap_page = SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: Time.current,
      **page
    )
    Seznam::UrlStatus.create!(
      sitemap_page: sitemap_page,
      url: sitemap_page.url,
      state: state
    )
  end

  it "has nothing to show before a sync" do
    expect(standing).not_to be_any
  end

  it "counts the sitemap's pages by state, most common first, without those gone from it" do
    status("/a", "indexed")
    status("/b", "crawled")
    status("/c", "crawled")
    status("/gone", "error", removed_from_sitemap_at: Time.current)

    expect([standing.indexed, standing.checked]).to eq([1, 3])
    expect(standing.states.to_a).to eq([["crawled", 2], ["indexed", 1]])
  end

  it "takes each figure from the last day that has it" do
    Seznam::IndexDay.create!(date: Date.current - 1, indexed: 30, failed: 2)
    Seznam::IndexDay.create!(date: Date.current, indexed: 31)

    expect([standing.latest(:indexed).indexed, standing.latest(:failed).failed]).to eq([31, 2])
  end
end
