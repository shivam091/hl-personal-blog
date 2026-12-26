# encoding: UTF-8

require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def seed
    PageView.collection.insert_many([
      {
        "_id" => "/post/busy",
        "slug" => "/post/busy",
        "url" => "https://blog.example.com/post/busy",
        "countriesByDay" => {
          "2026-10-10" => {"IN" => 120, "US" => 30},
          "2026-09-01" => {"US" => 5}
        },
        "devices" => {"desktop" => 3, "mobile" => 1},
        "referrers" => {"google_com" => 2, "direct" => 2}
      },
      {
        "_id" => "/post/quiet",
        "slug" => "/post/quiet",
        "url" => "https://blog.example.com/post/quiet",
        "countriesByDay" => {"2026-10-11" => {"DE" => 2}}
      }
    ])
    PageLike.collection.insert_one(
      "_id" => "/post/busy",
      "slug" => "/post/busy",
      "likeCount" => 8,
      "countriesByDay" => {"2026-10-10" => {"IN" => 6}}
    )
    NewsletterSubscriber.collection.insert_one(
      "email" => "reader@example.com",
      "country" => "IN",
      "subscribedAt" => Time.zone.parse("2026-10-09 10:00")
    )
    Message.collection.insert_one(
      "name" => "Asha",
      "email" => "asha@example.com",
      "message" => "Loved the post",
      "country" => "IN",
      "createdAt" => Time.zone.parse("2026-10-11 09:00")
    )
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def tiles
    page.css("dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
  end

  it "shows changes and the period before unless the comparison is turned off" do
    seed

    get root_path
    expect(page.css("dl dd[title^='Compared with']")).to be_present
    expect(page.at_css("section[aria-labelledby=views-and-likes]").text).to include("17 Aug, 2026 – 13 Sep, 2026")
    expect(page.at_css("#period-compare a[aria-current]").text.squish).to eq("Previous period 17 Aug, 2026 – 13 Sep, 2026")
    expect(page.at_css("[aria-controls=period-compare]").text.squish).to eq("Compare: vs previous period")
    expect(page.at_css("#compare-countries").key?("hidden")).to be(true)
    expect(page.at_css("#compare-countries a[aria-current]")).to be_nil

    get root_path(compare: "off")
    expect(page.css("#kpis ~ * dd[title^='Compared with'], dl dd[title^='Compared with']")).to be_empty
    expect(page.at_css("section[aria-labelledby=views-and-likes]").text).not_to include("–")
    expect(page.at_css("#period-compare a[aria-current]").text.squish).to eq("No comparison")
  end

  it "shows each page's, type's and country's change beside its figure, and names what needs a comparison when it's off" do
    seed

    get root_path

    views = page.css("#top-pages ~ div table tbody tr").map do |row|
      row.css("td")[1].text.squish
    end
    expect(views.first).to match(/\A150 \(\+\d+%\)\z/)
    expect(views.last).to eq("2 (new)")

    get root_path(compare: "off")

    expect(page.css("#top-pages ~ div table tbody tr").map do |row|
      row.css("td")[1].text.squish
    end).to eq(%w[150 2])
    expect(page.at_css("#page-changes").parent.text).to include("shows once a comparison is picked")
    expect(page.at_css("#growing-countries").parent.text).to include("shows once a comparison is picked")
    expect(page.css("#country-funnel ~ div tbody tr td")[1].text.squish).to eq("120")
  end

  it "compares with a week back or with picked dates, even ones after the period" do
    seed

    get root_path(from: "2026-09-04", to: "2026-09-04", compare: "week")
    expect(page.at_css("[aria-controls=period-compare]").text.squish).to eq("Compare: vs same period last week")
    expect(page.at_css("#period-compare a[aria-current]").text.squish).to eq("Same period last week 28 Aug, 2026")

    get root_path(from: "2026-09-01", to: "2026-09-01", compare: "custom", vs_from: "2026-10-10", vs_to: "2026-10-11", country: "US")
    expect(page.at_css("[aria-controls=period-compare]").text.squish).to eq("Compare: vs custom range")
    expect(page.at_css("#compare-custom").key?("hidden")).to be(false)
    expect(page.at_css("#compare-custom input[name=vs_from]")["value"]).to eq("2026-10-10")
    form = page.css("#compare-custom input[type=hidden]").to_h do |input|
      [input["name"], input["value"]]
    end
    expect(form).to eq("from" => "2026-09-01", "to" => "2026-09-01", "compare" => "custom", "country" => "US")
    views = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Views")
    end
    expect(views.at_css("dd[title]")["title"]).to eq("Compared with 10 Oct, 2026 – 11 Oct, 2026")
    expect([views.at_css("dd[title]").text.squish, views.at_css("dd[title] .text-red-700")]).to match(["83.3%", be_present])
  end

  it "compares a country with another over the same days, from one menu with the country filter" do
    seed

    get root_path(country: "IN", compare: "country", vs: "US")
    expect(page.at_css("#compare-countries a[aria-current]")["href"]).to include("compare=country", "vs=US", "country=IN")
    expect(page.at_css("#period-country a[aria-current]")["href"]).to include("country=IN", "vs=US")
    views = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Views")
    end
    expect(views.at_css("dd[title]")["title"]).to eq("Compared with US")
    expect(views.at_css("dd[title]").text.squish).to eq("300.0%")
    expect(page.at_css("#growing-countries").parent.text).to include("comparing by period")

    get root_path(compare: "country", vs: "US", from: "2026-10-01", to: "2026-10-11")
    expect(page.css("#custom-period input[name=vs]").map do |input|
      input["value"]
    end).to eq(["US"])
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("vs=US")
  end

  it "cuts the period's end back from what's excluded, keeping it as other dates are picked" do
    get root_path(from: "2026-09-20", to: "2026-10-12", exclude: "month")

    menu = page.at_css("#period-exclude")
    expect(page.at_css("[aria-controls=period-exclude]").text.squish).to eq("Excluding: Current month")
    expect(page.text).to include("#{I18n.l(Date.new(2026, 9, 20))} – #{I18n.l(Date.new(2026, 9, 30))}")
    expect(page.css("#custom-period input[type=date]").map do |input|
      input["value"]
    end).to eq(%w[2026-09-20 2026-10-12])
    expect(page.at_css("#custom-period input[name=exclude]")["value"]).to eq("month")
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("exclude=month")

    links = menu.css("a").to_h do |link|
      [link.at_css("span span").text, link["href"]]
    end
    expect(links.keys).to eq(["Nothing", "Today", "Yesterday", "Last 3 days", "Current week", "Current month", "Current quarter", "Weekends"])
    expect(links["Nothing"]).not_to include("exclude")
    expect(links["Current week"]).to include("exclude=week", "from=2026-09-20", "to=2026-10-12")
    expect(menu.at_css("a[aria-current]").text).to include("Current month")
  end

  it "names the days each choice excludes, and won't exclude what the period doesn't reach" do
    get root_path(from: "2026-09-20", to: "2026-10-11")

    disabled = page.css("#period-exclude [aria-disabled=true]")
    expect(disabled.map { |option| option.at_css("span span").text }).to eq(["Today", "Current week"])
    expect(disabled.map(&:text)).to all(include("Not in this period"))
    month = page.css("#period-exclude a").find do |link|
      link.text.include?("Current month")
    end
    expect(month.css("time").map { |time| time["datetime"] }).to eq(%w[2026-10-01 2026-10-12])
  end

  it "leaves out days of one's own from the middle of the period, keeping them as other choices are made" do
    seed
    get root_path(from: "2026-10-01", to: "2026-10-11", exclude: "custom", ex_from: "2026-10-04", ex_to: "2026-10-06")

    expect(page.at_css("[aria-controls=period-exclude]").text.squish).to eq("Excluding: Custom range")
    form = page.at_css("#exclude-custom form")
    expect(form.css("input[type=date]").map do |input|
      input.to_h.values_at("name", "value", "min", "max")
    end).to eq([
      %w[ex_from 2026-10-04 2026-10-01 2026-10-11], %w[ex_to 2026-10-06 2026-10-01 2026-10-11]
    ])
    expect(form.at_css("input[name=exclude]")["value"]).to eq("custom")
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("exclude=custom", "ex_from=2026-10-04", "ex_to=2026-10-06")
    expect(page.at_css("#period-exclude a")["href"]).not_to include("ex_from")
  end

  it "leaves out weekends, saying so beside the dates" do
    get root_path(from: "2026-09-28", to: "2026-10-11", exclude: "weekends")

    expect(page.at_css("[aria-controls=period-exclude]").text.squish).to eq("Excluding: Weekends")
    expect(page.at_css("#period-exclude a[aria-current]").text.squish).to eq("Weekends Saturdays and Sundays")
    expect(page.text).to include("excl. weekends")
  end

  it "leaves one country out of the figures, keeping it out as other dates are picked" do
    seed

    get root_path(ex_country: "IN", from: "2026-10-06", to: "2026-10-11")
    views = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Views")
    end
    expect(views.at_css("dd").text.squish).to start_with("32")
    expect(page.at_css("[aria-controls=period-exclude]").text.squish).to start_with("Excluding:").and end_with("IN")
    expect(page.at_css("#exclude-countries a[aria-current]")["href"]).to include("ex_country=IN")
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("ex_country=IN")
    expect(page.at_css("nav[aria-label=Exclude] a")["href"]).not_to include("ex_country")

    get root_path(country: "US")
    expect(page.at_css("#exclude-countries")).to be_nil
    expect(page.at_css("#period-exclude").text).to include("Only what's picked is shown")
  end

  it "won't exclude what would leave the period no days" do
    get root_path(from: "2026-10-12", to: "2026-10-12")

    disabled = page.css("#period-exclude [aria-disabled=true]").map do |option|
      option.at_css("span span").text
    end
    expect(disabled).to eq(["Today", "Yesterday", "Last 3 days", "Current week", "Current month", "Current quarter", "Weekends"])
    expect(page.css("#period-exclude a").map do |link|
      link.at_css("span span").text
    end).to eq(["Nothing"])
  end

  it "opens a calendar from the custom range's fields, which fills them in and leaves them to be sent" do
    get root_path(from: "2026-10-01", to: "2026-10-11")

    form = page.at_css("#custom-period form[data-controller=date-picker]")
    expect(form["data-date-picker-today-value"]).to eq("2026-10-12")
    expect(form["data-date-picker-week-start-value"]).to eq("1")
    calendar = form.at_css("[data-date-picker-target=calendar]")
    expect(calendar["popover"]).to eq("manual")
    expect(calendar.css("[role=columnheader]").map do |heading|
      heading["aria-label"]
    end).to eq(%w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday])
    expect(calendar.css("[role=grid] [role=gridcell] button[data-date-picker-target=day]").size).to eq(42)
    expect(calendar.css("table, th, tr")).to be_empty
    expect(form.css("input[type=date]").to_h do |input|
      [input["name"], [input["value"], input["data-date-picker-target"]]]
    end)
      .to eq("from" => ["2026-10-01", "from"], "to" => ["2026-10-11", "to"])
    expect(form.at_css("input[name=from]")["data-action"]).to include("click->date-picker#open")
  end

  it "marks the days entries were published on the views chart, naming them in the day's readout" do
    seed
    FeedEntry.create!(
      url: "https://blog.example.com/post/busy",
      name: "Busy post",
      type: "post",
      published_at: Time.zone.parse("2026-10-10 08:00"),
      last_modified_at: Time.zone.parse("2026-10-10 08:00")
    )
    FeedEntry.create!(
      url: "https://blog.example.com/post/old",
      name: "Old post",
      type: "post",
      published_at: Time.zone.parse("2025-01-01"),
      last_modified_at: Time.zone.parse("2025-01-01")
    )

    get root_path

    chart = page.at_css("section[aria-labelledby=views-and-likes]")
    readouts = chart.css("rect[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])
    end
    published = readouts.select do |tip|
      tip["rows"].any? { |row| row["name"] == "Published" }
    end
    expect(published.map do |tip|
      [tip["title"], tip["rows"].find { |row| row["name"] == "Published" }["value"]]
    end).to eq([["Day 12", "Busy post"]])
    expect(chart.css("span[data-event]").size).to eq(2)
    likes = chart.css("g[data-tip]").map { |bar| JSON.parse(bar["data-tip"]) }.find do |tip|
      tip["rows"].first["period"] == "Sat, 10 Oct 2026"
    end
    expect(likes["rows"].find { |row| row["name"] == "Published" }).to include("name" => "Published", "value" => "Busy post")
  end

  it "marks publishing days on the subscriber and search charts, by week where a chart is switched to weeks" do
    seed
    FeedEntry.create!(
      url: "https://blog.example.com/post/busy",
      name: "Busy post",
      type: "post",
      published_at: Time.zone.parse("2026-10-10 08:00"),
      last_modified_at: Time.zone.parse("2026-10-10 08:00")
    )
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 10),
      page: "https://blog.example.com/post/busy",
      page_path: "/post/busy",
      clicks: 3,
      impressions: 40,
      position: 4.0
    )

    get root_path(subscribers_by: "week")

    subscribers = page.at_css("#subscribers-growth ~ div")
    expect(subscribers.css("span[data-event]").size).to eq(2)
    week = subscribers.css("[data-tip]").map do |bar|
      JSON.parse(bar["data-tip"])
    end.find do |tip|
      tip["title"].start_with?("Week") && tip["rows"].any? do |row|
        row["name"] == "Published"
      end
    end
    expect(week["title"]).to match(/\AWeek \d+\z/)
    expect(week["rows"].find { |row| row["name"] == "Published" }).to include("name" => "Published", "value" => "Busy post")
    expect(page.at_css("section[aria-labelledby=search]").css("span[data-event]").size).to eq(1)
  end

  it "lists what needs attention, linking each to where to look, and nothing when all is well" do
    get root_path
    expect(page.at_css("#anomalies")).to be_nil

    Google::SafeBrowsing::LinkCheck.create!(
      url: "https://bad.example.com/",
      threat_types: ["MALWARE"]
    )

    get root_path

    link = page.at_css("#anomalies ~ ul a")
    expect(link.text.squish).to include("Unsafe outbound links")
    expect(link["href"]).to eq(google_safe_browsing_link_checks_path)
  end

  it "is the root page, marked current in the nav" do
    get root_path

    expect(response).to have_http_status(:ok)
    current = page.css("nav[aria-label=Main] a[aria-current=page][href='/']")
    expect(current.map { |link| link.text.strip }).to include("Dashboard")
  end

  it "shows the period's totals with charts, top pages, countries and the latest records" do
    seed

    get root_path

    expect(tiles).to eq("Views" => "152", "Likes" => "6", "Subscribers" => "1", "Messages" => "1", "Unique visitors" => "0", "Engaged views" => "—")
    expect(page.css("section[aria-labelledby=views-and-likes] svg[role=img]").size).to eq(2)
    expect(page.css("#top-pages ~ div table tbody tr td:first-child").map do |td|
      td.text.strip
    end).to eq(%w[/post/busy /post/quiet])
    expect(page.at_css("#country-funnel ~ div tbody tr td").text.squish).to eq("🇮🇳 IN")
    expect(page.at_css("#referrers ~ div").text).to include("Search", "Direct")
    expect(response.body).to include("Loved the post", "reader@example.com", "Devices · all time")
    india = page.css("#countries ~ div svg path[data-tip]").map do |path|
      JSON.parse(path["data-tip"])
    end.find do |tip|
      tip["title"] == "🇮🇳 India"
    end
    expect(india["rows"]).to eq([{"value" => "120", "name" => "Views"}])
    expect(page.css("section[aria-labelledby=country-shares] table tbody tr th").map(&:text)).to eq(["10 Oct, 2026", "11 Oct, 2026"])
  end

  it "narrows the figures to one country and keeps it in the period links" do
    seed

    get root_path(country: "us", from: "2026-08-01", to: "2026-10-12")

    expect(tiles["Views"]).to eq("35")
    expect(page.at_css("#period-country a[aria-current]")["href"]).to include("country=US")
    expect(page.at_css("nav[aria-label=Period] a[href*='from=2026-10-05']")["href"]).to include("country=US")
    expect(page.at_xpath("//nav[@aria-label='Period']//a[@aria-label='28 days']")["href"]).to eq("/?country=US")
  end

  it "shows Google's figures beside the blog's own, with its index and freshness" do
    seed
    Google::SearchConsole::Stat.create!(
      search_type: "web",
      date: Date.new(2026, 10, 10),
      clicks: 12,
      impressions: 300,
      position: 4.0
    )
    day = Date.new(2026, 10, 10)
    store_mixpanel(day => [
      mixpanel_view(day, "/post/busy", session: "s-1", device: "reader"),
      mixpanel_view(day, "/post/quiet", session: "s-1", device: "reader", time: Time.zone.parse("2026-10-10 12:05")),
      mixpanel_event(
        "page_leave",
        time: Time.zone.parse("2026-10-10 12:06"),
        path: "/post/quiet",
        session_id: "s-1",
        "$device_id" => "reader",
        "distinct_id" => "$device:reader",
        engaged_seconds: 60
      ),
      mixpanel_view(day, "/post/busy", session: "s-2", device: "glancer")
    ])
    busy = SitemapPage.create!(
      url: "https://blog.example.com/post/busy",
      last_modified_at: Time.zone.parse("2026-10-01")
    )
    Google::SearchConsole::UrlInspection.create!(
      sitemap_page: busy,
      verdict: "PASS"
    )
    SitemapPage.create!(
      url: "https://blog.example.com/post/quiet",
      last_modified_at: Time.zone.parse("2026-10-02")
    )

    get root_path

    search = page.css("section[aria-labelledby=search] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(search).to include("Clicks" => "12", "Impressions" => "300")

    mixpanel = page.css("section[aria-labelledby=mixpanel] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(mixpanel).to eq("Visitors" => "2", "Sessions" => "2", "Engagement rate" => "50%", "Reading time per session" => "30s")
    expect(page.css("section[aria-labelledby=mixpanel] li").map do |li|
      li.text.squish
    end).to eq(["Blog's own count", "Mixpanel"])

    expect(page.at_css("#google-index ~ div").text.squish).to include("1 of 2 pages indexed by Google", "/post/quiet")
    expect(page.css("#data-freshness ~ div table tbody tr").size).to eq(SyncRequest::KINDS.size)
    expect(page.css("#country-funnel ~ div thead th").map { |th| th.text.strip }).to include("Google clicks", "Mixpanel views")
  end

  it "shows uploaded AI impressions beside search's own, except while a country is picked" do
    seed
    Google::SearchConsole::Stat.create!(
      search_type: "web",
      date: Date.new(2026, 10, 10),
      clicks: 12,
      impressions: 300,
      position: 4.0
    )
    Google::SearchConsole::GenerativeAiStat.create!(
      search_type: "Web",
      date: Date.new(2026, 10, 10),
      impressions: 42,
      clicks: 3
    )

    get root_path
    search = page.css("section[aria-labelledby=search] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(search).to include("AI impressions · Web" => "42", "AI clicks · Web" => "3")

    get root_path(search_figure: "impressions")
    expect(page.at_css("section[aria-labelledby=search]").text).to include("Impressions per day")
    expect(page.css("section[aria-labelledby=bing], section[aria-labelledby=yandex]").text).not_to include("Impressions per day")

    expect(page.at_css("#generative-ai-freshness").text.squish).to include("Generative AI upload", "Up to #{I18n.l(Date.new(2026, 10, 10))}")

    get root_path(country: "IN")
    expect(page.at_css("section[aria-labelledby=search]").text.squish).to include("AI impressions and clicks aren't split by country")
    expect(page.css("section[aria-labelledby=search] dl dt").map do |dt|
      dt.text.squish
    end).not_to include(a_string_starting_with("AI impressions"))
  end

  it "sets Bing's figures and crawl beside Google's, except its figures while a country is picked" do
    seed
    Bing::Stat.create!(
      report: "site",
      date: Date.new(2026, 10, 10),
      clicks: 7,
      impressions: 120
    )
    Bing::Stat.create!(
      report: "query",
      date: Date.new(2026, 10, 10),
      query: "css grid",
      clicks: 2,
      impressions: 40,
      position: 3.0
    )
    Bing::AiDay.create!(date: Date.new(2026, 10, 10), citations: 5)
    busy = SitemapPage.create!(
      url: "https://blog.example.com/post/busy",
      last_modified_at: Time.utc(2026, 10, 5)
    )
    quiet = SitemapPage.create!(
      url: "https://blog.example.com/post/quiet",
      last_modified_at: Time.utc(2026, 10, 5)
    )
    Bing::UrlInfo.create!(
      sitemap_page: busy,
      url: busy.url,
      last_crawled_at: Time.utc(2026, 10, 1)
    )
    Bing::UrlInfo.create!(sitemap_page: quiet, url: quiet.url)

    get root_path

    bing = page.css("section[aria-labelledby=bing] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(bing).to include("Clicks" => "7", "Impressions" => "120", "Average position" => "3.0", "AI citations" => "5")
    expect(page.at_css("section[aria-labelledby=bing-crawl]").text.squish).to include("1 of 2 checked pages crawled by Bing", "/post/busy")

    get root_path(country: "IN")

    expect(page.at_css("section[aria-labelledby=bing]").text.squish).to include("Bing doesn't split its figures by country")
    expect(page.css("section[aria-labelledby=bing] dl")).to be_empty
    expect(page.at_css("section[aria-labelledby=bing-crawl]").text.squish).to include("1 of 2 checked pages crawled by Bing")
  end

  it "sets Yandex's figures and index beside the other engines', and a country's own figures while one is picked" do
    seed
    Yandex::Stat.create!(
      report: "site",
      date: Date.new(2026, 10, 10),
      clicks: 6,
      impressions: 150,
      position: 7.0
    )
    busy = SitemapPage.create!(
      url: "https://blog.example.com/post/busy",
      last_modified_at: Time.current
    )
    quiet = SitemapPage.create!(
      url: "https://blog.example.com/post/quiet",
      last_modified_at: Time.current
    )
    Yandex::UrlStatus.create!(
      sitemap_page: busy,
      url: busy.url,
      state: "in_search"
    )
    Yandex::UrlStatus.create!(
      sitemap_page: quiet,
      url: quiet.url,
      state: "excluded",
      excluded_reason: "LOW_QUALITY"
    )
    Yandex::HealthDay.create!(date: Date.new(2026, 10, 11), quality_index: 30)
    Yandex::SiteProblem.create!(
      code: "NO_REGIONS",
      severity: "RECOMMENDATION",
      state: "PRESENT"
    )

    get root_path

    yandex = page.css("section[aria-labelledby=yandex] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(yandex).to include("Clicks" => "6", "Impressions" => "150", "CTR" => "4.0%", "Average position" => "7.0")
    index = page.at_css("section[aria-labelledby=yandex-index]").text.squish
    expect(index).to include("1 of 2 sitemap pages in Yandex search", "Site quality index 30", "Low quality", "No region is set for the site")

    {"IN" => 40, "US" => 30}.each do |code, impressions|
      Yandex::Stat.create!(
        report: "country",
        date: Date.new(2026, 10, 10),
        country: code,
        page_path: "/post/busy",
        clicks: 2,
        impressions: impressions
      )
    end
    impressions = -> {
      page.css("section[aria-labelledby=yandex] dl > div")[1].at_css("dd span").text.strip
    }

    get root_path(country: "IN")
    expect(impressions.()).to eq("40")
    expect(page.at_css("section[aria-labelledby=yandex]").text).to include("can be lower than its totals")

    get root_path(ex_country: "IN")
    expect(impressions.()).to eq("30")

    get root_path(country: "FR")
    expect(page.at_css("section[aria-labelledby=yandex]").text.squish).to include("isn't one of the")
    expect(page.css("section[aria-labelledby=yandex] dl")).to be_empty
    expect(page.at_css("section[aria-labelledby=yandex-index]").text.squish).to include("1 of 2 sitemap pages in Yandex search")
  end

  it "shows visits from Seznam and how the sitemap pages stand with it, except the visits while a country is picked" do
    store_mixpanel(Date.new(2026, 10, 10) => [mixpanel_view(Date.new(2026, 10, 10), "/post/busy", session: "s-1", device: "reader")])
    %w[search.seznam.cz search.seznam.cz asistent.seznam.cz].each_with_index do |domain, index|
      Mixpanel::Session.create!(
        _id: "seznam-#{index}",
        device_id: "seznam-#{index}",
        date: Date.new(2026, 10, 10),
        referring_domain: domain,
        landing_path: "/post/busy"
      )
    end
    {"/post/busy" => "indexed", "/post/quiet" => "crawled"}.each do |path, state|
      sitemap_page = SitemapPage.create!(
        url: "https://blog.example.com#{path}",
        last_modified_at: Time.current
      )
      Seznam::UrlStatus.create!(
        sitemap_page: sitemap_page,
        url: sitemap_page.url,
        state: state
      )
    end
    Seznam::IndexDay.create!(date: Date.new(2026, 10, 11), indexed: 30)

    get root_path(from: "2026-10-10", to: "2026-10-10")

    visits = page.css("section[aria-labelledby=seznam] dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(visits).to eq("From search" => "2", "From its assistant" => "1")
    index = page.at_css("section[aria-labelledby=seznam-index]").text.squish
    expect(index).to include("1 of 2 sitemap pages in Seznam's index", "Pages in the index 30", "Crawled, not in the index")

    get root_path(country: "IN")

    expect(page.at_css("section[aria-labelledby=seznam]").text.squish).to include("left out while one is picked")
    expect(page.at_css("section[aria-labelledby=seznam-index]").text.squish).to include("1 of 2 sitemap pages in Seznam's index")
  end

  it "links the Mixpanel card to its overview and acquisition pages, keeping the period" do
    get root_path(from: "2026-10-01", to: "2026-10-10")

    links = page.css("section[aria-labelledby=mixpanel] p a").to_h do |a|
      [a.text.squish, a["href"]]
    end
    expect(links).to include(
      "Overview" => mixpanel_overview_path(from: "2026-10-01", to: "2026-10-10"),
      "Acquisition" => mixpanel_acquisition_path(from: "2026-10-01", to: "2026-10-10")
    )
  end

  it "sets Mixpanel's visitors and sessions against the day before, and narrows them to a picked country" do
    seed
    store_mixpanel(
      Date.new(2026, 10, 9) => [mixpanel_view(Date.new(2026, 10, 9), "/post/busy", session: "s-0", device: "reader")],
      Date.new(2026, 10, 10) => [
        mixpanel_view(Date.new(2026, 10, 10), "/post/busy", session: "s-1", device: "reader"),
        mixpanel_view(Date.new(2026, 10, 10), "/post/busy", session: "s-2", device: "visitor", country: "US")
      ]
    )

    get root_path(from: "2026-10-10", to: "2026-10-10")
    tile = page.css("section[aria-labelledby=mixpanel] dl > div").find do |div|
      div.at_css("dt").text.include?("Sessions")
    end
    expect(tile.at_css("dd span").text.strip).to eq("2")
    expect(tile.css("dd").last["title"]).to eq("Compared with #{Period.new({from: "2026-10-10", to: "2026-10-10"}).previous}")
    expect(tile.css("dd").last.text.squish).to eq("100.0%")

    get root_path(from: "2026-10-10", to: "2026-10-10", country: "US")
    expect(page.css("section[aria-labelledby=mixpanel] dl > div").to_h do |div|
      [div.at_css("dt").xpath("text()").text.squish, div.at_css("dd span").text.strip]
    end)
      .to include("Visitors" => "1", "Sessions" => "1")
    expect(page.at_css("section[aria-labelledby=mixpanel]").text).not_to include("GA")
  end

  it "counts unique visitors across the period, with no change until the kept markers reach its start" do
    PageViewSeen.collection.insert_many([
      {
        "slug" => "/a",
        "day" => "2026-10-10",
        "ipHash" => "one",
        "country" => "IN"
      },
      {
        "slug" => "/b",
        "day" => "2026-10-11",
        "ipHash" => "one",
        "country" => "IN"
      },
      {
        "slug" => "/a",
        "day" => "2026-10-11",
        "ipHash" => "two",
        "country" => "US"
      }
    ])

    get root_path
    visitors = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Unique visitors")
    end
    expect(visitors.at_css("dd span").text).to eq("2")
    expect(visitors.text).not_to include("Counted from")

    get root_path(from: "2026-10-10", to: "2026-10-12", country: "IN")
    expect(tiles["Unique visitors"]).to eq("1")
  end

  it "counts engaged views with their share, and a change only once the period before was counted too" do
    seed
    PageView.collection.update_one({"_id" => "/post/busy"}, {
      "$set" => {
        "engagedByDay" => {
          "2026-10-08" => 5,
          "2026-10-09" => 10,
          "2026-10-10" => 30
        }
      }
    })
    engaged = -> {
      page.css("dl > div").find do |tile|
        tile.at_css("dt").text.include?("Engaged views")
      end.text.squish
    }

    get root_path(from: "2026-10-10", to: "2026-10-10")
    expect(tiles["Engaged views"]).to eq("30")
    expect(engaged.call).to include("20.0% of views · ", "200")

    get root_path(from: "2026-10-09", to: "2026-10-10")
    expect(engaged.call).to include("No earlier data")

    get root_path(from: "2026-10-07", to: "2026-10-07")
    expect(engaged.call).to include("— Counts from 8 Oct")

    get root_path(from: "2026-10-10", to: "2026-10-10", country: "IN")
    expect(engaged.call).to include("— All countries only")
  end

  it "switches one share card's buckets on its own, and keeps the choice in the page's links" do
    seed

    get root_path(country_shares_by: "week")

    expect(page.at_css("#country-shares").text.squish).to eq("Country share by week")
    select = page.at_css("select#country-shares-by")
    expect(select["data-chart-granularity-param-value"]).to eq("country_shares_by")
    expect(select.css("option").map do |option|
      [option["value"], option["selected"]]
    end).to eq([["day", nil], ["week", "selected"]])
    expect(page.at_css("select#views-and-likes-by option[selected]")["value"]).to eq("day")
    expect(page.css("nav[aria-label='Country metric'] a").map do |link|
      link["href"]
    end).to all(include("country_shares_by=week"))

    get root_path(from: "2026-10-06", to: "2026-10-12")

    expect(page.at_css("#country-shares").text.squish).to eq("Country share by day")
    expect(page.at_css("select#country-shares-by")).to be_nil
  end

  it "switches the views and likes charts without resetting the countries card's metric" do
    seed

    get root_path(views_and_likes_by: "week", by: "likes")

    expect(page.at_css("select#views-and-likes-by option[selected]")["value"]).to eq("week")
    expect(page.at_css("nav[aria-label='Country metric'] a[aria-current]").text).to eq("Likes")
    expect(page.css("nav[aria-label='Country metric'] a").map do |link|
      link["href"]
    end).to all(include("views_and_likes_by=week"))
  end

  it "switches the sign-up and message charts apart from each other" do
    seed

    get root_path(messages_by: "week")

    expect(page.at_css("#messages-over-time").text.squish).to eq("Messages by week")
    expect(page.at_css("section[aria-labelledby=subscribers-growth]").text).to include("New per day")
    expect(page.at_css("select#subscribers-by option[selected]")["value"]).to eq("day")
  end

  it "splits each day's views into unique visitors and repeat views, from the day visitors were counted, beside the bots' share" do
    seed
    PageView.collection.update_one({"_id" => "/post/busy"}, {
      "$set" => {"visitorCount" => 150, "botsByDay" => {"2026-10-12" => 50}}
    })
    PageViewSeen.collection.insert_many([
      {
        "slug" => "/post/busy",
        "day" => "2026-10-10",
        "ipHash" => "one",
        "country" => "IN"
      },
      {
        "slug" => "/post/quiet",
        "day" => "2026-10-11",
        "ipHash" => "one",
        "country" => "DE"
      },
      {
        "slug" => "/post/quiet",
        "day" => "2026-10-11",
        "ipHash" => "two",
        "country" => "DE"
      }
    ])

    get root_path

    card = page.at_css("#audience").parent
    days = card.css("g[data-tip]").map { |bar| JSON.parse(bar["data-tip"]) }
    expect(days.map do |day|
      [day["title"], day["rows"].map { |row| row["value"] }]
    end).to eq([
      ["Day 1", %w[1 149]], ["Day 2", %w[2 0]]
    ])
    expect(card.text.squish).to include("50 of 200 hits (25.0%)")
    expect(card.text).not_to include("are counted from")
  end

  context "with bots dated" do
    before do
      seed
      PageView.collection.update_one({"_id" => "/post/busy"}, {
        "$set" => {"visitorCount" => 150, "botsByDay" => {"2026-10-11" => 4}}
      })
      PageView.collection.update_one({"_id" => "/post/quiet"}, {
        "$set" => {"botsByDay" => {"2026-10-11" => 3, "2026-10-12" => 1}}
      })
      PageViewSeen.collection.insert_many([
        {
          "slug" => "/post/busy",
          "day" => "2026-10-10",
          "ipHash" => "one",
          "country" => "IN"
        },
        {
          "slug" => "/post/quiet",
          "day" => "2026-10-11",
          "ipHash" => "one",
          "country" => "DE"
        }
      ])
    end

    def bot_readings
      page.at_css("#audience").parent.css("g[data-tip]").map do |bar|
        JSON.parse(bar["data-tip"])["rows"].find do |row|
          row["name"] == "Bot hits"
        end&.dig("value")
      end
    end

    it "draws each day's bot hits over the views, a gap before they were dated, and keeps the all-time share until then" do
      get root_path

      expect(bot_readings).to eq(["No data", "7"])
      expect(page.at_css("#audience").parent.text.squish).to include("Bots, all time", "8 of 158 hits")
    end

    it "gives the period's own bot share once every day of it is dated" do
      get root_path(from: "2026-10-11", to: "2026-10-12", compare: "off")

      expect(page.at_css("#audience").parent.text.squish).to include("Bots, 11 Oct, 2026 – 12 Oct, 2026", "8 of 10 hits (80.0%)")
    end

    it "leaves bots out of a country's chart, since they have no country" do
      get root_path(country: "DE")

      expect(bot_readings.compact).to be_empty
    end
  end

  it "follows the period for devices and referrers once they're dated" do
    PageView.collection.insert_one(
      "_id" => "/a",
      "slug" => "/a",
      "devices" => {"tablet" => 50},
      "referrers" => {"bing_com" => 50},
      "devicesByDay" => {"2026-10-10" => {"mobile" => 3}},
      "referrersByDay" => {"2026-10-10" => {"google_com" => 3}}
    )

    get root_path

    expect(page.at_css("#devices").text.strip).to eq("Devices")
    expect(page.at_css("#devices ~ div").text).to include("Mobile")
    expect(page.at_css("#devices ~ div").text).not_to include("Tablet")
    expect(page.at_css("#referrers ~ div").text).to include("Search")
  end

  it "charts the device and referrer mix by day once they're dated" do
    PageView.collection.insert_one(
      "_id" => "/a",
      "slug" => "/a",
      "devicesByDay" => {"2026-10-10" => {"mobile" => 3, "desktop" => 1}},
      "referrersByDay" => {"2026-10-10" => {"google_com" => 3, "direct" => 1}}
    )

    get root_path

    devices = JSON.parse(page.at_css("section[aria-labelledby=device-shares] rect[data-tip]")["data-tip"])
    expect(devices["title"]).to eq("Sat, 10 Oct, 2026")
    expect(devices["rows"].map { |row| [row["name"], row["value"]] }).to eq([
      ["Mobile", "75.0% · 3"], ["Desktop", "25.0% · 1"], ["Other", "0.0% · 0"]
    ])
    expect(page.css("section[aria-labelledby=referrer-shares] table thead th").map(&:text)).to eq(["Day", "google.com", "Direct", "Other"])
  end

  it "leaves out the mixes before devices and referrers are dated" do
    PageView.collection.insert_one("_id" => "/a", "slug" => "/a", "devices" => {"tablet" => 5})

    get root_path

    expect(page.at_css("#device-shares")).to be_nil
    expect(page.at_css("#referrer-shares")).to be_nil
  end

  it "falls back to all-time devices before any are dated" do
    PageView.collection.insert_one("_id" => "/a", "slug" => "/a", "devices" => {"tablet" => 5})

    get root_path

    expect(page.at_css("#devices").text.strip).to eq("Devices · all time")
    expect(page.at_css("#devices ~ div").text).to include("Tablet")
  end

  it "shows empty states with no data" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(
      "No views in this period.",
      "No messages yet.",
      "No Search Console figures yet.",
      "No Mixpanel figures yet.",
      "No sitemap pages yet.",
      "No feed entries yet."
    )
  end

  it "starts the views chart on its first day with data, by day or by week, against as far into the period compared with" do
    seed

    [[{views_and_likes_by: "day"}, "Day 1", ["Tue, 1 Sep 2026", "Tue, 21 Apr 2026"]], [{}, "Week 1", ["31 Aug – 6 Sep, 2026", "20 Apr – 26 Apr, 2026"]]].each do |query, title, periods|
      get root_path(from: "2026-06-01", to: "2026-10-11", **query)

      first = page.at_css("section[aria-labelledby=views-and-likes] rect[data-tip]").then do |hit|
        JSON.parse(hit["data-tip"])
      end
      expect([first["title"], first["rows"].map { |row| row["period"] }]).to eq([title, periods])
    end
  end

  it "opens the views and likes charts on days, keeping another bucket once picked across periods" do
    seed

    get root_path

    card = page.at_css("section[aria-labelledby=views-and-likes]")
    expect(card.at_css("select#views-and-likes-by option[selected]")["value"]).to eq("day")

    get root_path(views_and_likes_by: "week")

    expect(page.at_css("select#views-and-likes-by option[selected]")["value"]).to eq("week")
    expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("views_and_likes_by=week")
    card = page.at_css("section[aria-labelledby=views-and-likes]")
    weeks = card.css("rect[data-tip]").map { |hit| JSON.parse(hit["data-tip"]) }.select do |tip|
      tip["rows"].first.values_at("name", "period") == ["Views", "5 Oct – 11 Oct, 2026"]
    end
    expect(weeks.first["title"]).to match(/\AWeek \d+\z/)
    expect(weeks.first["rows"].first["value"]).to eq("152")
  end

  it "reads each compared figure as its metric and the day it stands for, with the change under the current one" do
    seed

    get root_path

    card = page.at_css("section[aria-labelledby=views-and-likes]")
    tips = card.css("rect[data-tip]").map { |hit| JSON.parse(hit["data-tip"]) }
    tip = tips.find do |t|
      t["rows"].size == 2 &&
        t["rows"].last["name"] == "Views" &&
        t["rows"].last["period"]
    end
    expect(tip["title"]).to match(/\ADay \d+\z/)
    expect(tip["rows"].map { |row| row["name"] }).to all(eq("Views"))
    expect(tip["rows"].map { |row| row["period"] }).to all(match(/\A\w{3}, \d+ \w{3} \d{4}\z/))
    expect(tip["rows"].first).to include("change")
    expect(tip["rows"].first["tone"]).to be_between(-1, 1)
  end

  it "draws the period before on the list-size, sign-up and message charts, and the heatmap's cells, unless comparison is off" do
    seed

    get root_path
    labels = page.css("#subscribers-growth [role=img], #messages-over-time [role=img]").map do |chart|
      chart["aria-label"]
    end
    expect(labels).to all(include("against"))
    tips = page.css("#page-country-heatmap ~ div [data-tip]").map do |cell|
      JSON.parse(cell["data-tip"])
    end
    expect(tips.flat_map { |tip| tip["rows"] }).to include(a_hash_including("dotted" => true))

    get root_path(compare: "off")
    labels = page.css("#subscribers-growth [role=img], #messages-over-time [role=img]").map do |chart|
      chart["aria-label"]
    end
    expect(labels).not_to include(a_string_including("against"))
    tips = page.css("#page-country-heatmap ~ div [data-tip]").map do |cell|
      JSON.parse(cell["data-tip"])
    end
    expect(tips.flat_map { |tip| tip["rows"] }).not_to include(a_hash_including("dotted" => true))
  end
end
