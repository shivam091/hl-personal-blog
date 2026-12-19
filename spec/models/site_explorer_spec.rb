# encoding: UTF-8

require "rails_helper"

RSpec.describe SiteExplorer do
  around { |example|
    travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run }
  }

  let(:period) { Period.new({from: "2026-12-05", to: "2026-12-18"}) }

  def page(path, verdict: nil, **inspection)
    sitemap_page = SitemapPage.create!(
      url: "https://example.com#{path}",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: sitemap_page,
      verdict: verdict,
      **inspection
    ) if verdict
    sitemap_page
  end

  def explorer(**options)
    described_class.new(period, **options)
  end

  it "files pages into folders by their path, the site's own pages at the top" do
    page("/")
    page("/about")
    page("/post/css/grid")
    page("/post/git/rebase")
    page("/tag/css")

    root = explorer.root
    expect(root.pages.map(&:path)).to eq(["/", "/about"])
    expect(root.children.keys).to contain_exactly("post", "tag")
    expect(root.children["post"].children.keys).to contain_exactly("css", "git")
    expect(root.children["post"].all_pages.map(&:path)).to contain_exactly("/post/css/grid", "/post/git/rebase")
  end

  it "lists the busiest folders first" do
    page("/post/a")
    page("/tag/a")
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/a",
      page_path: "/tag/a",
      clicks: 5,
      impressions: 50
    )
    Bing::Stat.create!(
      report: "page",
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/a",
      page_path: "/tag/a",
      clicks: 2,
      impressions: 9
    )

    folders = explorer.root.sorted_children
    expect(folders.map(&:name)).to eq(%w[tag post])
    expect(folders.first).to have_attributes(google_clicks: 5, google_impressions: 50, bing_clicks: 2, bing_impressions: 9)
  end

  it "works out each engine's CTR and position apart, a folder's position weighted by its pages' impressions" do
    page("/tag/a")
    page("/tag/b")
    page("/tag/c")
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/a",
      page_path: "/tag/a",
      clicks: 5,
      impressions: 50,
      position: 2
    )
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/b",
      page_path: "/tag/b",
      clicks: 0,
      impressions: 150,
      position: 10
    )
    Bing::Stat.create!(
      report: "page",
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/a",
      page_path: "/tag/a",
      clicks: 1,
      impressions: 4,
      position: 3
    )

    pages = explorer.root.children["tag"].pages.index_by(&:path)
    expect(pages["/tag/a"]).to have_attributes(google_ctr: 0.1, google_position: 2.0, bing_ctr: 0.25, bing_position: 3.0)
    expect(pages["/tag/c"]).to have_attributes(google_ctr: nil, google_position: nil, bing_ctr: nil, bing_position: nil)
    expect(explorer.root.children["tag"]).to have_attributes(google_ctr: 0.025, google_position: 8.0, bing_position: 3.0)
  end

  it "opens the folder asked for, or the top when there's no such folder" do
    page("/post/css/grid")

    expect(explorer(folder: "post/css").folder.path).to eq("post/css")
    expect(explorer(folder: "post/nope").folder).to be_root
  end

  it "takes the Google status from Google alone, leaving Bing's errors to the Bing column" do
    page("/a", verdict: "PASS")
    page("/b", verdict: "NEUTRAL", coverage_state: "Discovered - currently not indexed")
    page("/c")
    broken_on_bing = page("/d", verdict: "PASS")
    page("/e", verdict: "NEUTRAL", page_fetch_state: "SERVER_ERROR")
    Bing::UrlInfo.create!(
      sitemap_page: broken_on_bing,
      url: broken_on_bing.url,
      http_status: 500,
      fetched_at: 1.day.ago
    )

    statuses = explorer.root.pages.to_h { |row| [row.path, row.status] }
    expect(statuses).to eq("/a" => "indexed", "/b" => "excluded", "/c" => "unchecked", "/d" => "indexed", "/e" => "error")
    expect(explorer.root.pages.find { |row| row.path == "/d" }.bing_state).to eq("failed")
    expect(explorer.root.statuses).to include("indexed" => 2, "excluded" => 1, "unchecked" => 1, "error" => 1, "warning" => 0)
  end

  it "filters as Bing's Site Explorer does, a page in each issue it has" do
    page("/indexed", verdict: "PASS", last_crawled_at: Time.utc(2026, 12, 2))
    page("/dupe", verdict: "NEUTRAL", coverage_state: "Duplicate, Google chose different canonical than user", last_crawled_at: Time.utc(2026, 12, 2))
    page("/blocked", verdict: "NEUTRAL", robots_txt_state: "DISALLOWED", last_crawled_at: Time.utc(2026, 12, 2))
    page("/noindex", verdict: "NEUTRAL", indexing_state: "BLOCKED_BY_META_TAG", last_crawled_at: Time.utc(2026, 12, 2))
    page("/unknown", verdict: "NEUTRAL", coverage_state: "URL is unknown to Google")
    page("/odd", verdict: "NEUTRAL", coverage_state: "Crawled - currently not indexed", last_crawled_at: Time.utc(2026, 12, 2))
    gone = page("/gone", verdict: "NEUTRAL", last_crawled_at: Time.utc(2026, 12, 2))
    Bing::UrlInfo.create!(
      sitemap_page: gone,
      url: gone.url,
      http_status: 404,
      fetched_at: 1.day.ago
    )

    matching = ->(issue) { explorer(issue: issue).listed_pages.map(&:path) }
    expect(matching.("indexed")).to eq(["/indexed"])
    expect(matching.("canonical")).to eq(["/dupe"])
    expect(matching.("robots")).to eq(["/blocked"])
    expect(matching.("noindex")).to eq(["/noindex"])
    expect(matching.("not_crawled")).to eq(["/unknown"])
    expect(matching.("not_found")).to eq(["/gone"])
    expect(matching.("other")).to eq(["/odd"])
    expect(matching.("all").size).to eq(7)
    expect(explorer(issue: "nonsense").issue).to eq("all")
  end

  it "counts a folder's matching pages under it, however deep" do
    page("/post/css/grid", verdict: "PASS")
    page("/post/css/flex", verdict: "NEUTRAL")
    page("/post/intro", verdict: "PASS")

    filtered = explorer(issue: "indexed")
    expect(filtered.matching_count(filtered.root.children["post"])).to eq(2)
    expect(explorer(folder: "post", issue: "indexed").listed_pages.map(&:path)).to eq(["/post/intro"])
  end

  it "leaves out pages taken out of the sitemap" do
    page("/kept")
    page("/gone").update!(removed_from_sitemap_at: Time.utc(2026, 12, 10))

    expect(explorer.root.all_pages.map(&:path)).to eq(["/kept"])
  end

  it "reads Bing's state off its crawl date, as Bing answers 0 for the HTTP code of crawled pages" do
    crawled = page("/crawled")
    waiting = page("/waiting")
    refused = page("/refused")
    gone = page("/gone")
    page("/unasked")
    Bing::UrlInfo.create!(
      sitemap_page: crawled,
      url: crawled.url,
      last_crawled_at: Time.utc(2026, 12, 17),
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: waiting,
      url: waiting.url,
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: refused,
      url: refused.url,
      error: "UnknownError (HTTP 400)",
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: gone,
      url: gone.url,
      http_status: 404,
      fetched_at: 1.day.ago
    )

    states = explorer.root.pages.to_h { |row| [row.path, row.bing_state] }
    expect(states).to eq("/crawled" => "crawled", "/gone" => "failed", "/refused" => "refused", "/unasked" => "unchecked", "/waiting" => "not_crawled")
    expect(explorer.root.bing_crawled).to eq(1)
  end

  it "picks out the pages one engine has and the other hasn't, leaving out those Bing hasn't been asked about" do
    google_only = page("/google-only", verdict: "PASS")
    page("/never-asked", verdict: "PASS")
    both = page("/both", verdict: "PASS")
    bing_only = page("/bing-only", verdict: "NEUTRAL")
    Bing::UrlInfo.create!(
      sitemap_page: google_only,
      url: google_only.url,
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: both,
      url: both.url,
      last_crawled_at: Time.utc(2026, 12, 17),
      fetched_at: 1.day.ago
    )
    Bing::UrlInfo.create!(
      sitemap_page: bing_only,
      url: bing_only.url,
      last_crawled_at: Time.utc(2026, 12, 17),
      fetched_at: 1.day.ago
    )

    expect(explorer(issue: "google_only").listed_pages.map(&:path)).to eq(["/google-only"])
    expect(explorer(issue: "bing_only").listed_pages.map(&:path)).to eq(["/bing-only"])
  end

  it "counts Yandex's clicks and pages in search in each folder, its position apart from the others'" do
    found = page("/tag/a")
    page("/tag/b")
    Yandex::UrlStatus.create!(
      sitemap_page: found,
      url: found.url,
      state: "in_search"
    )
    Yandex::Stat.create!(
      report: "page",
      date: Date.new(2026, 12, 10),
      page: "https://example.com/tag/a",
      page_path: "/tag/a",
      clicks: 2,
      impressions: 8,
      position: 4
    )

    folder = explorer.root.children["tag"]
    expect(folder).to have_attributes(clicks: 2, yandex_clicks: 2, yandex_ctr: 0.25, yandex_position: 4.0, google_position: nil, yandex_in_search: 1)
    expect(folder.pages.map(&:yandex_state)).to eq(%w[in_search unchecked])
  end

  it "picks out the pages Google and Yandex disagree on, leaving out those Yandex hasn't been checked for" do
    excluded = page("/excluded", verdict: "PASS")
    yandex_only = page("/yandex-only", verdict: "NEUTRAL")
    both = page("/both", verdict: "PASS")
    page("/unchecked", verdict: "PASS")
    Yandex::UrlStatus.create!(
      sitemap_page: excluded,
      url: excluded.url,
      state: "excluded",
      excluded_reason: "LOW_QUALITY"
    )
    Yandex::UrlStatus.create!(
      sitemap_page: yandex_only,
      url: yandex_only.url,
      state: "in_search"
    )
    Yandex::UrlStatus.create!(
      sitemap_page: both,
      url: both.url,
      state: "in_search"
    )

    expect(explorer(issue: "yandex_excluded").listed_pages.map(&:path)).to eq(["/excluded"])
    expect(explorer(issue: "yandex_only").listed_pages.map(&:path)).to eq(["/yandex-only"])
  end
end
