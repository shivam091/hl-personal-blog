# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::DiscoveryDelays do
  def entry(path, published:, discovered: nil)
    url = "https://blog.example.com#{path}"
    FeedEntry.create!(
      url: url,
      name: path,
      type: "post",
      published_at: published,
      last_modified_at: published
    )
    page = SitemapPage.create!(url: url, last_modified_at: published)
    Bing::UrlInfo.create!(
      sitemap_page: page,
      url: url,
      discovered_at: discovered,
      fetched_at: Time.current
    )
  end

  it "buckets the days from publishing to discovery, leaving out entries from before the move" do
    published = described_class::SINCE.in_time_zone + 9.hours
    entry("/same-day", published: published, discovered: published + 2.hours)
    entry("/five-days", published: published, discovered: published + 5.days)
    entry("/reused", published: published, discovered: published - 1.day)
    entry("/waiting", published: published)
    entry("/older", published: published - 1.day, discovered: published + 9.days)

    delays = described_class.new

    expect(delays.days).to contain_exactly(0, 5)
    expect(delays.counts).to include("0" => 1, "4–7" => 1, "8–14" => 0)
    expect(delays.median).to eq(2.5)
    expect(delays.undiscovered).to eq(1)
  end
end
