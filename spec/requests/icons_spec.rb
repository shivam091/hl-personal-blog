# encoding: UTF-8

require "rails_helper"

RSpec.describe "Icons", type: :request do
  let(:sprite) {
    Nokogiri::XML(Rails.root.join("app/assets/images/icons.svg").read)
  }
  let(:symbols) { sprite.css("symbol").map { |symbol| symbol["id"] } }

  it "is a valid sprite with unique symbols" do
    expect(sprite.errors).to be_empty
    expect(symbols).to eq(symbols.uniq)
  end

  # A missing symbol renders as blank space, with no error anywhere.
  it "only uses icons the sprite has" do
    indexed = SitemapPage.create!(
      url: "https://example.com/a",
      last_modified_at: Time.utc(2026, 7, 5)
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: indexed,
      verdict: "PASS"
    )
    SitemapPage.create!(
      url: "https://example.com/b",
      last_modified_at: Time.utc(2026, 7, 5)
    )

    get google_search_console_url_inspections_path

    used = Nokogiri::HTML5(response.body).css("svg use").map do |use|
      use["href"].split("#").last
    end
    expect(used).not_to be_empty
    expect(used.uniq - symbols).to be_empty
  end

  it "shows table controls as icons only, still named for screen readers" do
    page = SitemapPage.create!(
      url: "https://example.com/a",
      last_modified_at: Time.utc(2026, 7, 5)
    )

    get google_search_console_url_inspections_path

    row = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=not-inspected] tbody tr")
    inspect = row.at_css("form[action='#{inspect_url_sitemap_page_path(page)}'] button")
    expect(inspect.text.strip).to be_empty
    expect(inspect["aria-label"]).to eq("Inspect #{page.url} now")
  end
end
