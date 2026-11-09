# encoding: UTF-8

require "rails_helper"

RSpec.describe "Image search", type: :request do
  let(:site) { "https://blog.example.com" }

  around { |example|
    travel_to(Time.zone.local(2026, 10, 12, 12)) { example.run }
  }

  def cover(name, page, verdict: nil, coverage: nil)
    sitemap_page = SitemapPage.create!(
      url: "#{site}#{page}",
      last_modified_at: Time.utc(2026, 10, 1)
    )
    if verdict
      Google::SearchConsole::UrlInspection.create!(
        sitemap_page: sitemap_page,
        verdict: verdict,
        coverage_state: coverage,
        inspected_at: Time.utc(2026, 10, 10)
      )
    end
    SitemapImage.create!(
      url: "#{site}/assets/#{name}.webp",
      page_url: sitemap_page.url,
      last_modified_at: sitemap_page.last_modified_at
    )
  end

  def image_stat(page, impressions, date: Date.new(2026, 10, 10), type: "image", clicks: 0)
    Google::SearchConsole::Stat.create!(
      search_type: type,
      date: date,
      page: "#{site}#{page}",
      page_path: page,
      clicks: clicks,
      impressions: impressions,
      position: 12.0
    )
  end

  def document
    Nokogiri::HTML5(response.body)
  end

  def rows
    document.css("tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }
    end
  end

  before do
    cover("grid", "/post/css/grid", verdict: "PASS", coverage: "Submitted and indexed")
    cover("new", "/snippet/new", verdict: "NEUTRAL", coverage: "Discovered - currently not indexed")
    cover("waiting", "/tutorial/waiting")
    image_stat("/post/css/grid", 40, clicks: 2)
    image_stat("/snippet/new", 500, type: "web")
  end

  it "gives each image its page's image search figures and index status, web search left out" do
    get google_search_console_images_path(compare: "off")

    expect(rows.map { |row| row.values_at(1, 2, 3, 4, 5) }).to eq([
      ["/post/css/grid grid.webp", "Indexed Submitted and indexed", "40", "2", "12.0"],
      ["/snippet/new new.webp", "Excluded Discovered - currently not indexed", "0", "0", "—"],
      ["/tutorial/waiting waiting.webp", "Not inspected yet", "0", "0", "—"]
    ])
  end

  it "narrows to images shown, not shown, or on a page Google hasn't indexed" do
    expected = {
      "shown" => %w[grid.webp],
      "not_shown" => %w[new.webp waiting.webp],
      "page_not_indexed" => %w[new.webp]
    }

    expected.each do |status, images|
      get google_search_console_images_path(status: status)
      expect(rows.map { |row| row[1].split.last }).to eq(images)
    end
  end

  it "finds an image by its page, and totals a page with two images once" do
    SitemapImage.create!(
      url: "#{site}/assets/grid-2.webp",
      page_url: "#{site}/post/css/grid"
    )

    get google_search_console_images_path(q: "/post/css/", compare: "off")

    expect(rows.map { |row| row[1].split.last }).to eq(%w[grid-2.webp grid.webp])
    expect(document.css("thead tr").last.css("td").map do |cell|
      cell.text.squish
    end.compact_blank).to eq(%w[40 2])
  end

  it "compares with the period before only once that was synced" do
    get google_search_console_images_path(from: "2026-10-10", to: "2026-10-10")
    expect(rows.first[3]).to eq("40")

    image_stat("/post/css/grid", 20, date: Date.new(2026, 10, 9))
    get google_search_console_images_path(from: "2026-10-10", to: "2026-10-10")
    expect(rows.first[3]).to include("40", "100%")
  end

  it "exports the filtered images" do
    get google_search_console_images_path(format: :csv, status: "page_not_indexed")

    csv = CSV.parse(response.body, headers: true)
    expect(csv.map do |row|
      row.values_at("Image", "Image search impressions", "Page coverage")
    end)
      .to eq([["#{site}/assets/new.webp", "0", "Discovered - currently not indexed"]])
  end
end
