# encoding: UTF-8

require "rails_helper"

RSpec.describe "Sitemap images", type: :request do
  def image(name, page_url, **attributes)
    SitemapImage.create!(
      url: "https://example.com/#{name}.webp",
      page_url: page_url,
      **attributes
    )
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def listed
    page.css("table tbody tr img").map { |thumbnail| thumbnail["src"] }
  end

  let!(:first) {
    image("a", "https://example.com/post/a", last_modified_at: Time.utc(2026, 12, 1))
  }
  let!(:second) {
    image("b", "https://example.com/post/ab", last_modified_at: Time.utc(2026, 11, 1))
  }

  before do
    SitemapPage.create!(
      url: "https://example.com/post/a",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    SitemapPage.create!(
      url: "https://example.com/post/ab",
      last_modified_at: Time.utc(2026, 11, 1),
      removed_from_sitemap_at: Time.utc(2026, 12, 5)
    )
  end

  it "lists every image with the page it's on, under the Sitemap menu link" do
    get sitemap_images_path

    expect(response).to have_http_status(:ok)
    expect(listed).to eq([first.url, second.url])
    expect(page.css("nav[aria-label=Breadcrumb] li").map do |crumb|
      crumb.text.squish
    end).to eq(%w[Dashboard Blog Sitemap Images])
    expect(page.at_css("nav[aria-label=Sitemap] a[aria-current=page]").text.squish).to eq("Images 2")
  end

  it "sorts, searches and filters by whether the page is still in the sitemap" do
    get sitemap_images_path(sort: "page_url", direction: "desc")
    expect(listed).to eq([second.url, first.url])

    get sitemap_images_path(q: "b.webp")
    expect(listed).to eq([second.url])

    get sitemap_images_path(status: "listed")
    expect(listed).to eq([first.url])

    get sitemap_images_path(status: "removed")
    expect(listed).to eq([second.url])
  end

  it "finds one page's images exactly when linked from it, and any containing the text when searched" do
    get sitemap_images_path(on: "https://example.com/post/a", on_match: "exact")
    expect(listed).to eq([first.url])

    get sitemap_images_path(on: "/post/a")
    expect(listed).to eq([first.url, second.url])
  end

  it "exports every matching image as CSV" do
    get sitemap_images_path(format: :csv, status: "listed")

    expect(CSV.parse(response.body)).to eq([SitemapImage::CSV_HEADERS, [first.url, first.page_url, "2026-12-01T00:00:00Z"]])
  end

  it "shows an empty state" do
    SitemapImage.delete_all
    get sitemap_images_path
    expect(response.body).to include("No images yet. Sync the sitemap.")
  end
end
