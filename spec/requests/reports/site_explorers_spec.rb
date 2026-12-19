# encoding: UTF-8

require "rails_helper"

RSpec.describe "Site explorer", type: :request do
  let!(:grid) { SitemapPage.create!(
    url: "https://example.com/post/css/grid",
    last_modified_at: Time.utc(2026, 12, 1)
  ) }
  let!(:flex) { SitemapPage.create!(
    url: "https://example.com/post/css/flex",
    last_modified_at: Time.utc(2026, 12, 1)
  ) }
  let!(:about) { SitemapPage.create!(
    url: "https://example.com/about",
    last_modified_at: Time.utc(2026, 12, 1)
  ) }

  before do
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: grid,
      verdict: "PASS",
      coverage_state: "Submitted and indexed"
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: flex,
      verdict: "NEUTRAL",
      coverage_state: "URL is unknown to Google"
    )
  end

  def document
    Nokogiri::HTML5(response.body)
  end

  def tree_item(selector = "")
    document.at_css("[role=tree] [role=treeitem]#{selector}")
  end

  def picked_in_tree
    tree_item("[aria-selected=true]").at_css("> div a").text.squish
  end

  it "shows the tree, opened down to the folder picked, with that folder's pages" do
    get reports_site_explorer_path(folder: "post/css")

    tree = document.css("[role=tree] [role=treeitem] > div a").map do |link|
      link.text.squish
    end
    expect(tree).to eq(["harshal-ladhe.in 3", "post 2", "css 2", "flex", "grid", "about"])
    expect(picked_in_tree).to eq("css 2")
    expect(tree_item("[data-path='/post/css']")["aria-expanded"]).to eq("true")
    expect(tree_item("[data-path='/post/css']").at_css("> [role=group]")["hidden"]).to be_nil
    expect(document.css("table tbody tr").map { |row| row.text.squish }).to contain_exactly(
      a_string_including("grid", "Indexed"),
      a_string_including("flex", "Excluded")
    )
  end

  it "lists the folder's own folders above its pages" do
    get reports_site_explorer_path

    rows = document.css("table tbody tr").map { |row| row.text.squish }
    expect(rows.first).to include("post", "2 URLs")
    expect(rows.last).to include("about", "Not inspected")
  end

  it "narrows to the filter picked, the tree's counts with it" do
    get reports_site_explorer_path(folder: "post/css", issue: "indexed")

    expect(document.css("table tbody tr").map { |row| row.text.squish }).to contain_exactly(a_string_including("grid"))
    expect(picked_in_tree).to eq("css 1")
    expect(document.css("[role=tree] [role=treeitem]").map do |item|
      item["data-name"]
    end).not_to include("flex", "about")
    expect(document.at_css("#site-explorer-issue option[selected]").text).to eq("Indexed URLs")
  end

  it "shows whether Bing has crawled each page, beside Google's status" do
    Bing::UrlInfo.create!(
      sitemap_page: grid,
      url: grid.url,
      fetched_at: 1.day.ago
    )

    get reports_site_explorer_path(folder: "post/css", issue: "google_only")

    expect(document.css("table tbody tr").map { |row| row.text.squish }).to contain_exactly(a_string_including("grid", "Indexed", "Not crawled"))
    information = document.css("section[aria-labelledby=folder-information] dl > div").map do |row|
      row.text.squish
    end
    expect(information).to include("Crawled by Bing 0 of 2")
  end

  it "shows whether each page is in Yandex search, and why the page picked isn't" do
    Yandex::UrlStatus.create!(
      sitemap_page: grid,
      url: grid.url,
      state: "excluded",
      excluded_reason: "LOW_QUALITY"
    )

    get reports_site_explorer_path(folder: "post/css", issue: "yandex_excluded", path: "/post/css/grid")

    expect(document.css("table tbody tr").map { |row| row.text.squish }).to contain_exactly(a_string_including("grid", "Indexed", "Excluded"))
    expect(document.at_css("section[aria-labelledby=picked-page]").text.squish).to include("Yandex Excluded Low quality")
    information = document.css("section[aria-labelledby=folder-information] dl > div").map do |row|
      row.text.squish
    end
    expect(information).to include("In Yandex search 0 of 2")
  end

  it "shows the page picked, with what can be done for it" do
    get reports_site_explorer_path(folder: "post/css", path: "/post/css/flex")

    expect(picked_in_tree).to eq("flex")
    panel = document.at_css("section[aria-labelledby=picked-page]")
    expect(panel.text.squish).to include("flex", "Excluded", "URL is unknown to Google")
    expect(panel.at_css("form[action='#{inspect_url_sitemap_page_path(flex)}']")).to be_present
    expect(panel.at_css("form[action='#{request_indexing_sitemap_page_path(flex)}']")).to be_present
    expect(panel.at_css("form[action='#{inspect_selected_bing_url_inspections_path}'] input[name='ids[]']")["value"]).to eq(flex.id.to_s)
  end

  it "exports every matching page under the folder" do
    get reports_site_explorer_path(format: :csv, folder: "post")

    rows = CSV.parse(response.body)
    expect(rows.first.first(3)).to eq(["URL", "Google status", "Google verdict"])
    expect(rows.drop(1).map(&:first)).to contain_exactly(grid.url, flex.url)
  end

  it "gives each engine's AI figures a column of their own, and the folder's their pages' sum" do
    Google::SearchConsole::GenerativeAiStat.create!(
      search_type: "Web",
      date: Date.new(2026, 9, 1),
      impressions: 9
    )
    Google::SearchConsole::GenerativeAiRow.create!(
      search_type: "Web",
      from: Date.new(2026, 9, 1),
      to: Date.new(2026, 9, 30),
      breakdown: "pages",
      label: grid.url,
      impressions: 9,
      clicks: 2
    )
    Bing::AiCitation.record("pages", [{label: flex.url, citations: 4}])

    get reports_site_explorer_path(folder: "post/css")
    information = document.at_css("section[aria-labelledby=folder-information]").text.squish
    expect(information).to include("Google AI impressions 9", "Google AI clicks 2", "Bing AI citations 4")

    get reports_site_explorer_path(format: :csv, folder: "post")
    rows = CSV.parse(response.body)
    expect(rows.to_h { |row| [row.first, row.last(3)] }).to include(
      grid.url => %w[9 2 0],
      flex.url => %w[0 0 4]
    )
  end
end
