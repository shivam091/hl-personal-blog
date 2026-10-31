# encoding: UTF-8

require "rails_helper"

RSpec.describe SitemapSyncService do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) {
    Faraday.new do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  }
  let(:sitemap_url) { "https://blog.example.com/sitemap.xml" }

  def urlset(*entries)
    urls = entries.map do |loc, lastmod|
      "<url><loc>#{loc}</loc>#{"<lastmod>#{lastmod}</lastmod>" if lastmod}<changefreq>weekly</changefreq></url>"
    end
    %(<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">#{urls.join}</urlset>)
  end

  def sync
    described_class.call(url: sitemap_url, connection: connection)
  end

  it "creates new pages and updates last modified on known ones" do
    known = SitemapPage.create!(
      url: "https://blog.example.com/about",
      last_modified_at: Time.utc(2026, 1, 1)
    )
    same = SitemapPage.create!(
      url: "https://blog.example.com/contact",
      last_modified_at: Time.utc(2026, 6, 19, 17, 11, 49)
    )
    stubs.get(sitemap_url) do
      [
        200,
        {},
        urlset(
          ["https://blog.example.com/about", "2026-08-23T14:42:36.000Z"],
          ["https://blog.example.com/contact", "2026-06-19T17:11:49.000Z"],
          ["https://blog.example.com/new-post", "2026-10-08T05:14:16.000Z"]
        )
      ]
    end

    result = sync

    expect(result.summary).to eq("1 created, 1 updated, 1 unchanged, 0 failed")
    expect(known.reload.last_modified_at).to eq(Time.utc(2026, 8, 23, 14, 42, 36))
    expect(same.reload.last_modified_at).to eq(Time.utc(2026, 6, 19, 17, 11, 49))
    expect(SitemapPage.find_by(url: "https://blog.example.com/new-post")).to have_attributes(
      last_modified_at: Time.utc(2026, 10, 8, 5, 14, 16)
    )
  end

  it "keeps pages that dropped out of the sitemap, marked removed until they come back" do
    old = SitemapPage.create!(
      url: "https://blog.example.com/old-post",
      last_modified_at: Time.utc(2026, 7, 5)
    )
    stubs.get(sitemap_url) do
      [200, {}, urlset(["https://blog.example.com/new", "2026-07-05"])]
    end

    expect(sync.summary).to eq("1 created, 1 updated, 0 unchanged, 0 failed")
    expect(SitemapPage.pluck(:url)).to contain_exactly(old.url, "https://blog.example.com/new")
    removed_at = old.reload.removed_from_sitemap_at
    expect(removed_at).to be_present

    travel 1.day do
      expect(sync.summary).to eq("0 created, 0 updated, 1 unchanged, 0 failed")
      expect(old.reload.removed_from_sitemap_at).to eq(removed_at)
    end

    back = Faraday::Adapter::Test::Stubs.new
    back.get(sitemap_url) do
      [200, {}, urlset([old.url, "2026-07-05"], ["https://blog.example.com/new", "2026-07-05"])]
    end
    described_class.call(url: sitemap_url, connection: Faraday.new do |faraday|
      faraday.adapter :test, back
    end)
    expect(old.reload.removed_from_sitemap_at).to be_nil
  end

  it "marks nothing removed when the sitemap lists no pages" do
    page = SitemapPage.create!(
      url: "https://blog.example.com/post",
      last_modified_at: Time.utc(2026, 7, 5)
    )
    stubs.get(sitemap_url) { [200, {}, urlset] }

    sync

    expect(page.reload.removed_from_sitemap_at).to be_nil
  end

  it "accepts day-only lastmod dates" do
    stubs.get(sitemap_url) do
      [200, {}, urlset(["https://blog.example.com/a", "2026-07-05"])]
    end

    sync

    expect(SitemapPage.find_by(url: "https://blog.example.com/a").last_modified_at).to eq(Time.utc(2026, 7, 5))
  end

  it "follows a sitemap index" do
    stubs.get(sitemap_url) do
      [200, {}, %(<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><sitemap><loc>https://blog.example.com/posts.xml</loc></sitemap></sitemapindex>)]
    end
    stubs.get("https://blog.example.com/posts.xml") do
      [200, {}, urlset(["https://blog.example.com/post/1", "2026-07-05"])]
    end

    expect(sync.created).to eq(1)
  end

  it "keeps each image listed under a page, under the first page that lists it, dated by that page" do
    SitemapImage.create!(
      url: "https://blog.example.com/old.webp",
      page_url: "https://blog.example.com/gone",
      last_modified_at: Time.utc(2026, 1, 1)
    )
    image = ->(loc) {
      "<image:image><image:loc>#{loc}</image:loc></image:image>"
    }
    stubs.get(sitemap_url) do
      [200, {}, %(<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" ) +
        %(xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">) +
        %(<url><loc>https://blog.example.com/post/a</loc><lastmod>2026-08-23</lastmod>#{image.("https://blog.example.com/a.webp")}#{image.("https://blog.example.com/shared.webp")}</url>) +
        %(<url><loc>https://blog.example.com/post/b</loc><lastmod>2026-09-01</lastmod>#{image.("https://blog.example.com/shared.webp")}</url>) +
        %(</urlset>)]
    end

    expect(sync.summary).to eq("4 created, 0 updated, 0 unchanged, 0 failed")
    expect(SitemapPage.count).to eq(2)
    expect(SitemapImage.order(url: :asc).pluck(:url, :page_url, :last_modified_at)).to eq([
      ["https://blog.example.com/a.webp", "https://blog.example.com/post/a", Time.utc(2026, 8, 23)],
      ["https://blog.example.com/old.webp", "https://blog.example.com/gone", Time.utc(2026, 1, 1)],
      ["https://blog.example.com/shared.webp", "https://blog.example.com/post/a", Time.utc(2026, 8, 23)]
    ])
  end

  it "reports invalid entries and carries on" do
    stubs.get(sitemap_url) do
      [200, {}, urlset(["ftp://blog.example.com/file", "2026-07-05"], ["https://blog.example.com/ok", "2026-07-05"])]
    end

    result = sync

    expect(result.created).to eq(1)
    expect(result.errors).to eq(["ftp://blog.example.com/file: URL must be an http(s) URL"])
  end

  it "reports an unreachable or malformed sitemap instead of raising" do
    stubs.get(sitemap_url) { [503, {}, "down"] }
    expect(sync.errors.first).to start_with("Couldn't read #{sitemap_url}")

    stubs.get("https://blog.example.com/broken.xml") do
      [200, {}, "<urlset><url>"]
    end
    broken = described_class.call(url: "https://blog.example.com/broken.xml", connection: connection)
    expect(broken.errors.first).to start_with("Couldn't read")
    expect(SitemapPage.count).to eq(0)
  end
end
