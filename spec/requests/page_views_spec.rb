# encoding: UTF-8

require "rails_helper"

RSpec.describe "Page views", type: :request do
  describe "GET /page_views" do
    it "lists pages busiest first with a per-country breakdown" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/quiet",
          "slug" => "/post/quiet",
          "url" => "https://blog.example.com/post/quiet",
          "visitorCount" => 1,
          "countries" => {"US" => 1}
        },
        {
          "_id" => "/post/busy",
          "slug" => "/post/busy",
          "url" => "https://blog.example.com/post/busy",
          "visitorCount" => 5,
          "countries" => {"IN" => 3, "US" => 2}
        }
      ])

      get page_views_path

      expect(response).to have_http_status(:ok)
      expect(response.body.index("/post/busy")).to be < response.body.index("/post/quiet")
      expect(response.body).to include("60.0%")
      expect(response.body).to include('aria-expanded="false"')
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("tbody a[href='#{page_view_path("/post/busy")}']").text).to eq("https://blog.example.com/post/busy")
      expect(page.at_css("tbody a[href='https://blog.example.com/post/busy']")["target"]).to eq("_blank")
      expect(Nokogiri::HTML5(response.body).css("thead th").map do |th|
        th.text.strip
      end).to include("URL")
    end

    it "maps the views of every matching page by country, however the list is paged" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "visitorCount" => 3,
          "countries" => {"IN" => 3}
        },
        {
          "_id" => "/post/b",
          "slug" => "/post/b",
          "url" => "https://blog.example.com/post/b",
          "visitorCount" => 2,
          "countries" => {"IN" => 1, "US" => 1}
        }
      ])

      get page_views_path

      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("[aria-labelledby=page-views-map] svg")).to be_present
      expect(page.at_css("[aria-labelledby=page-views-countries]").text.squish).to include("4")

      get page_views_path(q: "nothing-matches")
      expect(Nokogiri::HTML5(response.body).at_css("[aria-labelledby=page-views-map]")).to be_nil
    end

    it "exports every matching page as CSV with its countries" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/quiet",
          "slug" => "/post/quiet",
          "url" => "https://blog.example.com/post/quiet",
          "visitorCount" => 1,
          "countries" => {"US" => 1}
        },
        {
          "_id" => "/post/busy",
          "slug" => "/post/busy",
          "url" => "https://blog.example.com/post/busy",
          "visitorCount" => 5,
          "uniqueVisitorCount" => 4,
          "countries" => {"US" => 2},
          "countriesByDay" => {"2026-09-01" => {"IN" => 3}}
        }
      ])

      get page_views_path(format: :csv, q: "busy")

      expect(response.media_type).to eq("text/csv")
      rows = CSV.parse(response.body)
      expect(rows).to eq([PageView::CSV_HEADERS, ["https://blog.example.com/post/busy", "5", "4", nil, "0", "IN: 3; US: 2", nil, nil]])
    end

    it "finds the pages bots hit and how often, all time or in a span, busiest with bots first when sorted" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/clean",
          "slug" => "/post/clean",
          "url" => "https://blog.example.com/post/clean",
          "visitorCount" => 9
        },
        {
          "_id" => "/post/few",
          "slug" => "/post/few",
          "url" => "https://blog.example.com/post/few",
          "visitorCount" => 5,
          "botsByDay" => {"2026-10-10" => 1}
        },
        {
          "_id" => "/post/many",
          "slug" => "/post/many",
          "url" => "https://blog.example.com/post/many",
          "visitorCount" => 2,
          "botsByDay" => {"2026-10-01" => 4, "2026-10-11" => 2}
        }
      ])
      rows = lambda do
        Nokogiri::HTML5(response.body).css("tbody[data-controller=disclosure] > tr:first-child").map do |row|
          cells = row.css("td").map { |cell| cell.text.squish }
          [cells[2], cells[-2]]
        end
      end

      get page_views_path(bots: "any", sort: "bot_count")
      expect(Nokogiri::HTML5(response.body).css("thead th").map do |th|
        th.text.squish
      end).to include("Bot hits")
      expect(rows.call).to eq([["https://blog.example.com/post/many", "6"], ["https://blog.example.com/post/few", "1"]])

      get page_views_path(bots: "any", sort: "bot_count", from: "2026-10-09", to: "2026-10-11")
      expect(rows.call).to eq([["https://blog.example.com/post/many", "2"], ["https://blog.example.com/post/few", "1"]])

      get page_views_path(bots: "none")
      expect(rows.call).to eq([["https://blog.example.com/post/clean", "0"]])
    end

    it "counts views in a picked span from each page's days, all time staying the default" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/old",
          "slug" => "/post/old",
          "url" => "https://blog.example.com/post/old",
          "visitorCount" => 900,
          "countriesByDay" => {"2026-01-01" => {"US" => 900}}
        },
        {
          "_id" => "/post/new",
          "slug" => "/post/new",
          "url" => "https://blog.example.com/post/new",
          "visitorCount" => 9,
          "viewsByDay" => {"2026-10-09" => 2},
          "countriesByDay" => {
            "2026-10-10" => {"IN" => 6},
            "2026-10-12" => {"IN" => 1}
          }
        }
      ])

      get page_views_path
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("[aria-controls=period-menu]").text.squish).to eq("Period: All time")
      expect(page.css("tbody tr:first-child td:nth-child(3) a").first.text).to include("/post/old")

      get page_views_path(from: "2026-10-09", to: "2026-10-11", compare: "off")
      page = Nokogiri::HTML5(response.body)
      rows = page.css("tbody[data-controller=disclosure] > tr:first-child").map do |row|
        row.css("td").map { |cell| cell.text.squish }.values_at(2, 3)
      end
      expect(rows).to eq([["https://blog.example.com/post/new", "8"], ["https://blog.example.com/post/old", "0"]])
      expect(page.css("thead th").map { |th| th.text.squish }).not_to include(PageView.human_attribute_name(:unique_visitor_count))
      expect(page.at_css("tbody tr[hidden]").text).to include("IN", "ZZ")
      expect(page.at_xpath("//nav[@aria-label='More periods']//a[normalize-space()='All time']")["href"]).to eq(page_views_path)

      get page_views_path(format: :csv, from: "2026-10-09", to: "2026-10-11")
      expect(CSV.parse(response.body).second).to eq(["https://blog.example.com/post/new", "8", nil, "0", "IN: 6; ZZ: 2", nil, nil])
      expect(ExportRequest.first.filename).to eq("page-views-2026-10-09-to-2026-10-11.csv")
    end

    it "counts each page's engaged views, all time or in a span, and shows none before counting began" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/read",
          "slug" => "/post/read",
          "url" => "https://blog.example.com/post/read",
          "visitorCount" => 5,
          "countriesByDay" => {"2026-10-09" => {"IN" => 5}},
          "engagedByDay" => {"2026-10-09" => 1},
          "engagementByDay" => {
            "2026-10-09" => {"time" => 3, "move" => 2},
            "2026-10-11" => {"time" => 1, "move" => 1}
          }
        },
        {
          "_id" => "/post/bots",
          "slug" => "/post/bots",
          "url" => "https://blog.example.com/post/bots",
          "visitorCount" => 90,
          "countriesByDay" => {"2026-10-01" => {"US" => 90}}
        }
      ])
      engaged = lambda do
        # The countries beside the list are a table too, with headings of their own.
        list = Nokogiri::HTML5(response.body).at_css("tbody[data-controller=disclosure]").parent
        column = list.css("> thead tr:first-child th").map do |th|
          th.text.squish
        end.index("Engaged views")
        list.css("> tbody > tr:first-child").map do |row|
          row.css("td")[column].text.squish
        end
      end

      get page_views_path(sort: "engaged_count")
      expect(engaged.call).to eq(%w[4 0])

      get page_views_path(sort: "engaged_count", from: "2026-10-10", to: "2026-10-12", compare: "off")
      expect(engaged.call).to eq(%w[1 0])

      get page_views_path(from: "2026-10-01", to: "2026-10-03", compare: "off")
      expect(engaged.call).to eq(%w[— —])

      get page_view_path("/post/read")
      expect(Nokogiri::HTML5(response.body).css("dl dd").map do |dd|
        dd.text.strip
      end).to eq(%w[5 0 4 0 1])
    end

    it "shows an empty state when there are no page views" do
      get page_views_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("No page views yet.")
    end

    context "with more pages than fit on one page" do
      before do
        PageView.collection.insert_many((1..30).map do |n|
          slug = format("/post/%02d", n)
          {
            "_id" => slug,
            "slug" => slug,
            "url" => "https://blog.example.com#{slug}",
            "visitorCount" => n,
            "uniqueVisitorCount" => 31 - n,
            "updatedAt" => Time.utc(2026, 9, n),
            "countries" => {}
          }
        end)
      end

      def slugs
        response.body.scan(%r{/post/\d+}).uniq
      end

      it "paginates on the server, busiest first" do
        get page_views_path(page: 2)

        expect(slugs).to eq(%w[/post/05 /post/04 /post/03 /post/02 /post/01])
        expect(response.body).to include("26–30")
      end

      it "sorts by the frontend's camelCase fields through their aliases" do
        get page_views_path(sort: "unique_visitor_count", direction: "desc")
        expect(slugs.first(2)).to eq(%w[/post/01 /post/02])
        expect(response.body).to include('aria-sort="descending"')

        get page_views_path(sort: "url", direction: "asc")
        expect(slugs.first).to eq("/post/01")

        get page_views_path(sort: "updated_at", direction: "asc")
        expect(slugs.first).to eq("/post/01")
      end

      it "searches by URL and last updated range" do
        get page_views_path(q: "post/1", updated_from: "2026-09-12", updated_to: "2026-09-13")

        expect(slugs).to eq(%w[/post/13 /post/12])
        expect(response.body).to include("URL contains “post/1”", "Last updated from 12 Sep, 2026")
      end

      it "says when nothing matches" do
        get page_views_path(q: "nothing-like-this")

        expect(response.body).to include("No page views match.")
      end
    end
  end

  describe "GET /page-views/:id" do
    it "shows a page's totals, views by day with their countries, and its breakdowns" do
      PageView.collection.insert_one(
        "_id" => "/post/busy",
        "slug" => "/post/busy",
        "url" => "https://blog.example.com/post/busy",
        "visitorCount" => 6,
        "uniqueVisitorCount" => 4,
        "botsByDay" => {"2026-09-01" => 2},
        "countries" => {"US" => 1},
        "viewsByDay" => {"2026-08-30" => 1},
        "countriesByDay" => {"2026-09-01" => {"IN" => 3, "US" => 2}},
        "devices" => {"desktop" => 5, "mobile" => 1},
        "referrers" => {"internal" => 6}
      )

      get page_view_path("/post/busy")

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("h1").text).to eq("/post/busy")
      expect(page.css("dl dd").map { |dd| dd.text.strip }).to eq(%w[6 4 — 2 2])
      days = page.css("#views-by-day ~ div tbody tr").map do |tr|
        tr.css("td").map { |td| td.text.squish }
      end
      expect(days).to eq([["1 Sep, 2026", "5", "IN 3 US 2"], ["30 Aug, 2026", "1", "—"]])
      expect(response.body).to include("Desktop", "Mobile", "internal", "83.3%")
    end

    it "names the period's bots and their countries" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one(
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "botsByDay" => {"2026-10-10" => 3},
          "botSourcesByDay" => {
            "2026-10-10" => {"Googlebot|US" => 3},
            "2025-01-01" => {"OldBot|FR" => 1}
          }
        )

        get page_view_path("/post/a")

        page = Nokogiri::HTML5(response.body)
        expect(page.at_css("section[aria-labelledby=bot-names]").text.squish).to include("Googlebot 3")
        expect(page.at_css("section[aria-labelledby=bot-countries]").text.squish).to include("US 3")
        expect(response.body).not_to include("OldBot", "before names and countries were recorded")
      end
    end

    it "breaks the period's views down by device and referrer" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one(
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "devices" => {"tablet" => 9},
          "referrers" => {"bing_com" => 9},
          "devicesByDay" => {
            "2026-10-10" => {"mobile" => 3},
            "2026-08-01" => {"desktop" => 7}
          },
          "referrersByDay" => {
            "2026-10-10" => {"news_ycombinator_com" => 3},
            "2026-08-01" => {"direct" => 7}
          }
        )

        get page_view_path("/post/a")

        page = Nokogiri::HTML5(response.body)
        devices = page.at_css("#period-devices ~ div").text
        expect(devices).to include("Mobile")
        expect(devices).not_to include("Tablet", "Desktop")
        expect(page.at_css("#period-referrers ~ div").text).to include("news.ycombinator.com")
        expect(page.at_css("#referrers ~ div").text).to include("bing.com", "news.ycombinator.com", "direct")
        expect(response.body).not_to include("Dated from")

        get page_view_path("/post/a", from: "2026-07-01", to: "2026-10-12")

        expect(response.body).not_to include("Dated from")
      end
    end

    it "shows no note when a page's devices and referrers aren't dated yet" do
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "url" => "https://blog.example.com/post/a",
        "devices" => {"tablet" => 9}
      )

      get page_view_path("/post/a")

      expect(response.body).to include("No device data in this period.")
      expect(response.body).not_to include("Not dated for this page yet")
    end

    it "counts the visits AI assistants sent to the page, compared with the period before" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
        day = Date.new(2026, 10, 10)
        store_mixpanel(
          Date.new(2026, 9, 1) => [mixpanel_view(Date.new(2026, 9, 1), "/post/a")],
          day => [
            *Array.new(4) do
              mixpanel_view(day, "/post/a", "$referring_domain" => "www.perplexity.ai")
            end,
            *Array.new(9) do
              mixpanel_view(day, "/post/b", "$referring_domain" => "chatgpt.com")
            end
          ]
        )

        get page_view_path("/post/a", compare: "previous")

        expect(Nokogiri::HTML5(response.body).at_css("#page-ai-assistant-visits").text.squish).to eq("Visits from AI assistants 4 No earlier data")
      end
    end

    it "scores the page with its search, Mixpanel, feed and index status over the period" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one(
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "countriesByDay" => {"2026-10-10" => {"IN" => 3}}
        )
        FeedEntry.create!(
          url: "https://blog.example.com/post/a",
          name: "A post",
          type: "tutorial",
          published_at: Time.zone.parse("2026-09-01"),
          last_modified_at: Time.zone.parse("2026-09-02")
        )
        sitemap_page = SitemapPage.create!(
          url: "https://blog.example.com/post/a/",
          last_modified_at: Time.zone.parse("2026-09-02")
        )
        Google::SearchConsole::UrlInspection.create!(
          sitemap_page: sitemap_page,
          verdict: "PASS"
        )
        Google::SearchConsole::Stat.create!(
          search_type: "web",
          date: Date.new(2026, 10, 10),
          page: "https://blog.example.com/post/a",
          page_path: "/post/a",
          query: "a query",
          clicks: 2,
          impressions: 20,
          position: 3.0
        )
        day = Date.new(2026, 10, 10)
        leave = ->(session, seconds, scroll, heading) do
          mixpanel_event(
            "page_leave",
            time: Time.zone.parse("2026-10-10 12:10"),
            path: "/post/a",
            session_id: session,
            "$device_id" => session,
            "distinct_id" => "$device:#{session}",
            engaged_seconds: seconds,
            max_scroll_percent: scroll,
            last_heading: heading
          )
        end
        store_mixpanel(day => [
          mixpanel_view(day, "/post/a", session: "s-1", device: "reader"), leave.("s-1", 120, 100, "Wrap-up"),
          mixpanel_view(day, "/post/a", session: "s-2", device: "skimmer"), leave.("s-2", 20, 40, "Setting up"),
          mixpanel_view(day, "/post/a", session: "s-3", device: "skimmer"), leave.("s-3", 10, 20, "Setting up"),
          mixpanel_view(day, "/post/b", session: "s-4", device: "elsewhere")
        ])

        get page_view_path("/post/a", compare: "off")

        page = Nokogiri::HTML5(response.body)
        expect(page.at_css("#page-queries ~ div table tbody td").text).to eq("a query")
        links = page.css("section[aria-labelledby=page-search] a").to_h do |link|
          [link.text.squish, link["href"]]
        end
        expect(links).to eq(
          "Google performance" => google_search_console_performance_breakdown_path("pages", path: "/post/a", path_match: "exact", compare: "off"),
          "Queries for this page" => google_search_console_performance_breakdown_path("query-pages", path: "/post/a", path_match: "exact", compare: "off")
        )
        card = page.at_css("section[aria-labelledby=page-mixpanel]")
        rows = card.css("li").to_h do |li|
          li.css("span").first(2).map { |span| span.text.squish }
        end
        expect(rows).to include(
          "Views" => "3",
          "Visitors" => "2",
          "Sessions" => "3",
          "Reading time per view" => "50s",
          "Mean scroll" => "53%",
          "Read through" => "33.3%",
          "Where readers stop" => "Setting up",
          "Goal sessions" => "0"
        )
        expect(card.css("a").find { it.text.squish == "Sessions on this page" }["href"]).to eq(mixpanel_sessions_path(visited: "/post/a", compare: "off"))
        expect(card.text).not_to include("GA", "Google Analytics")
        expect(page.at_css("#page-status ~ ul").text.squish).to include("Tutorial: A post", "In the sitemap Yes", "Indexed by Google Indexed")
      end
    end

    it "shows the page's Bing figures and AI citations beside Google's, and when Bing last crawled it" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
        sitemap_page = SitemapPage.create!(
          url: "https://blog.example.com/post/a/",
          last_modified_at: Time.zone.parse("2026-09-02")
        )
        Bing::UrlInfo.create!(
          sitemap_page: sitemap_page,
          url: sitemap_page.url,
          last_crawled_at: Time.utc(2026, 10, 3)
        )
        Bing::Stat.create!(
          report: "page",
          date: Date.new(2026, 10, 5),
          page: "https://blog.example.com/post/a",
          page_path: "/post/a",
          clicks: 3,
          impressions: 30,
          position: 2.0
        )
        Bing::AiCitation.create!(
          kind: "pages",
          uploaded_at: Time.zone.parse("2026-10-01 10:00"),
          label: "https://blog.example.com/post/a",
          page_path: "/post/a",
          citations: 6
        )

        get page_view_path("/post/a", compare: "off")

        page = Nokogiri::HTML5(response.body)
        card = page.at_css("section[aria-labelledby=page-bing]")
        rows = card.css("li").to_h do |li|
          li.css("span").first(2).map { |span| span.text.squish }
        end
        expect(rows).to include(
          "Clicks" => "3",
          "Impressions" => "30",
          "CTR" => "10.0%",
          "Average position" => "2.0",
          "AI citations, uploaded 1 Oct, 2026" => "6"
        )
        expect(card.css("a").find { it.text.squish == "Bing performance" }["href"])
          .to eq(bing_performance_breakdown_path("pages", path: "/post/a", path_match: "exact", compare: "off"))
        expect(card.css("a").find { it.text.squish == "Queries for this page" }["href"])
          .to eq(bing_performance_breakdown_path("query-pages", path: "/post/a", path_match: "exact", compare: "off"))
        expect(page.at_css("#page-bing-queries").parent.text).to include("No Bing queries for this page")
        trend = page.at_css("section[aria-labelledby=page-bing-trend]")
        week = JSON.parse(trend.at_css("[data-tip]")["data-tip"])
        expect(week["rows"].first["period"]).to eq("28 Sep – 4 Oct, 2026")
        expect(page.at_css("#page-bing-crawl").text.squish).to eq("Bing last crawled 3 Oct, 2026")
      end
    end

    it "lists the page's top Bing queries, most seen first" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
        Bing::Stat.create!(
          report: "site",
          date: Date.new(2026, 10, 5),
          clicks: 1,
          impressions: 9
        )
        Bing::QueryPageStat.create!(
          date: Date.new(2026, 10, 5),
          query: "css grid",
          page: "https://blog.example.com/post/a",
          page_path: "/post/a",
          impressions: 3
        )
        Bing::QueryPageStat.create!(
          date: Date.new(2026, 10, 5),
          query: "grid areas",
          page: "https://blog.example.com/post/a",
          page_path: "/post/a",
          clicks: 1,
          impressions: 6
        )
        Bing::QueryPageStat.create!(
          date: Date.new(2026, 10, 5),
          query: "flexbox",
          page: "https://blog.example.com/post/b",
          page_path: "/post/b",
          impressions: 50
        )

        get page_view_path("/post/a", compare: "off")

        rows = Nokogiri::HTML5(response.body).css("section[aria-labelledby=page-bing-queries] tbody tr").map do |row|
          row.css("td").map { |td| td.text.squish }
        end
        expect(rows).to eq([["grid areas", "1", "6", "16.7%", "—"], ["css grid", "0", "3", "0.0%", "—"]])
      end
    end

    it "shows the page's Yandex figures, top queries and why it was excluded" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
        sitemap_page = SitemapPage.create!(
          url: "https://blog.example.com/post/a",
          last_modified_at: Time.current
        )
        Yandex::UrlStatus.create!(
          sitemap_page: sitemap_page,
          url: sitemap_page.url,
          state: "excluded",
          excluded_reason: "LOW_QUALITY"
        )
        names = {
          date: Date.new(2026, 10, 5),
          page: "https://blog.example.com/post/a",
          page_path: "/post/a"
        }
        Yandex::Stat.create!(
          report: "page",
          clicks: 2,
          impressions: 40,
          position: 6.0,
          **names
        )
        Yandex::Stat.create!(
          report: "query_page",
          query: "css grid",
          impressions: 3,
          **names
        )
        Yandex::Stat.create!(
          report: "query_page",
          query: "grid areas",
          clicks: 1,
          impressions: 6,
          **names
        )

        get page_view_path("/post/a", compare: "off")

        page = Nokogiri::HTML5(response.body)
        rows = page.css("section[aria-labelledby=page-yandex] li").to_h do |li|
          li.css("span").first(2).map { |span| span.text.squish }
        end
        expect(rows).to include("Clicks" => "2", "Impressions" => "40", "CTR" => "5.0%", "Average position" => "6.0")
        queries = page.css("section[aria-labelledby=page-yandex-queries] tbody tr").map do |row|
          row.css("td").map { |td| td.text.squish }
        end
        expect(queries).to eq([["grid areas", "1", "6", "16.7%", "—"], ["css grid", "0", "3", "0.0%", "—"]])
        expect(page.css("section[aria-labelledby=page-yandex-trend] [data-tip]")).not_to be_empty
        expect(page.at_css("#page-yandex-status").text.squish).to eq("Yandex Excluded Low quality")
      end
    end

    it "shows the page's AI impressions from the latest upload, naming the range Google totalled them over" do
      PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
      get page_view_path("/post/a")
      expect(Nokogiri::HTML5(response.body).at_css("#page-ai-impressions")).to be_nil

      Google::SearchConsole::GenerativeAiRow.create!(
        search_type: "Web",
        from: Date.new(2026, 9, 1),
        to: Date.new(2026, 9, 30),
        breakdown: "pages",
        label: "https://blog.example.com/post/a",
        impressions: 7,
        clicks: 2
      )
      Google::SearchConsole::GenerativeAiStat.create!(
        search_type: "Web",
        date: Date.new(2026, 9, 1),
        impressions: 7
      )
      get page_view_path("/post/a")

      expect(Nokogiri::HTML5(response.body).at_css("#page-ai-impressions").text.squish)
        .to eq("AI impressions, #{I18n.l(Date.new(2026, 9, 1))} – #{I18n.l(Date.new(2026, 9, 30))} 7")
      expect(Nokogiri::HTML5(response.body).at_css("#page-ai-clicks").text.squish).to end_with(" 2")
    end

    it "sets the period's views, likes and search figures against the period before, by day until another bucket is picked" do
      travel_to(Time.zone.parse("2026-10-12 12:00")) do
        PageView.collection.insert_one(
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "countriesByDay" => {
            "2026-10-10" => {"IN" => 30},
            "2026-09-10" => {"IN" => 10}
          }
        )

        get page_view_path("/post/a")

        card = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=period-views]")
        expect(card.at_css("p").text.squish).to eq("Views per day 30 in the period 200.0%")
        expect(card.at_css("p span[title^=Compared]")["title"]).to eq("Compared with 17 Aug, 2026 – 13 Sep, 2026")
        expect(card.at_css("select#chart-by option[selected]")["value"]).to eq("day")

        get page_view_path("/post/a", compare: "off", by: "week")

        expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=period-views] p").text.squish).to eq("Views per week 30 in the period")
      end
    end

    it "charts the page's clicks, impressions and position from its first synced day, with no data on days not synced" do
      PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a", "url" => "https://blog.example.com/post/a")
      [Date.new(2026, 10, 10), Date.new(2026, 10, 11)].each do |date|
        Google::SearchConsole::Stat.create!(
          search_type: "web",
          date: date,
          clicks: 9,
          impressions: 90,
          position: 5.0
        )
      end
      Google::SearchConsole::Stat.create!(
        search_type: "web",
        date: Date.new(2026, 10, 10),
        page: "https://blog.example.com/post/a",
        page_path: "/post/a",
        clicks: 2,
        impressions: 20,
        position: 3.0
      )

      get page_view_path("/post/a", from: "2026-10-09", to: "2026-10-11")

      tips = Nokogiri::HTML5(response.body).css("#page-search-trend ~ div rect[data-tip]").map do |hit|
        JSON.parse(hit["data-tip"])
      end
      expect(tips.map { |tip| tip["rows"].map { |row| row["value"] } }).to eq([
        %w[2 20 3.0], ["0", "0", "No data"]
      ])
    end

    it "shows the page's latest speed tests, each vital against Google's thresholds" do
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "url" => "https://blog.example.com/post/a"
      )
      Google::PageSpeed::Result.create!(
        url: "https://blog.example.com/post/a",
        page_path: "/post/a",
        strategy: "mobile",
        fetched_at: 1.day.ago,
        performance: 0.42,
        accessibility: 1,
        best_practices: 0.96,
        seo: 1,
        field_lcp_ms: 4500,
        field_inp_ms: 150,
        field_cls: 0.05,
        field_source: "page"
      )

      get page_view_path("/post/a")

      card = Nokogiri::HTML5(response.body).at_css("#page-speed").parent
      expect(card.css("li").map { |row| row.text.squish }).to eq(
        [
          "Performance 42", "Accessibility 100", "Best practices 96", "SEO 100",
          "LCP 4.5 s", "INP 150 ms", "CLS 0.05"
        ]
      )
      expect(card.at_css("[role=meter][aria-label^=LCP] span.absolute.w-1")["style"]).to eq("left: 75.0%")
      expect(card.text).to include("Not tested on desktop yet.")
    end

    it "sets the page's likes per 100 views beside the site's, once it has views enough for a rate" do
      PageView.collection.insert_many([
        {
          "_id" => "/post/a",
          "slug" => "/post/a",
          "url" => "https://blog.example.com/post/a",
          "visitorCount" => 200
        },
        {
          "_id" => "/post/b",
          "slug" => "/post/b",
          "url" => "https://blog.example.com/post/b",
          "visitorCount" => 800
        },
        {
          "_id" => "/post/c",
          "slug" => "/post/c",
          "url" => "https://blog.example.com/post/c",
          "visitorCount" => 50
        }
      ])
      PageLike.collection.insert_many([
        {"_id" => "/post/a", "slug" => "/post/a", "likeCount" => 6},
        {"_id" => "/post/b", "slug" => "/post/b", "likeCount" => 4}
      ])

      get page_view_path("/post/a")

      bars = Nokogiri::HTML5(response.body).css("#like-rate ~ div li [data-tip]").map do |bar|
        JSON.parse(bar["data-tip"])
      end
      expect(bars.map { |bar| [bar["title"], bar["rows"].first["value"]] }).to eq([["This page", "3.0"], ["Site average", "0.95"]])

      get page_view_path("/post/c")

      expect(Nokogiri::HTML5(response.body).at_css("#like-rate").parent.text).to include("too few for a like rate")
    end

    it "splits the page's views in the period by the reader's consent state" do
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "url" => "https://blog.example.com/post/a",
        "countriesByDay" => {"2026-10-10" => {"IN" => 100}},
        "consentByDay" => {
          "2026-10-10" => {
            "granted" => 50,
            "denied" => 20,
            "pending" => 10,
            "default" => 20
          }
        }
      )

      get page_view_path("/post/a", from: "2026-10-10", to: "2026-10-11")

      card = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=page-consent]")
      expect(card.css("[role=img]").map { it["aria-label"] }).to include(a_string_starting_with("This page's views in the period by the reader's consent state"))
      expect(card.text).to include("No banner needed", "Pending")
    end

    it "leaves out the consent card for a page without consent data in the period" do
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "url" => "https://blog.example.com/post/a",
        "countriesByDay" => {"2026-09-01" => {"IN" => 3}}
      )

      get page_view_path("/post/a")

      expect(Nokogiri::HTML5(response.body).at_css("#page-consent")).to be_nil
    end

    it "shows the home page, whose id is just a slash" do
      PageView.collection.insert_one("_id" => "/", "slug" => "/", "url" => "https://blog.example.com/", "visitorCount" => 1)

      get page_view_path("/")

      expect(request.path).to eq("/page-views/%2F")
      expect(response).to have_http_status(:ok)
    end

    it "never links a stored URL that isn't http(s)" do
      PageView.collection.insert_one("_id" => "/x", "slug" => "/x", "url" => "javascript:alert(1)", "visitorCount" => 1)

      get page_view_path("/x")
      expect(response.body).to include("javascript:alert(1)")
      expect(Nokogiri::HTML5(response.body).css("a").map { |a| a["href"] }).not_to include("javascript:alert(1)")

      get page_views_path
      expect(Nokogiri::HTML5(response.body).css("a").map { |a| a["href"] }).not_to include("javascript:alert(1)")
    end

    it "is not found for an unknown page" do
      get page_view_path("/nope")
      expect(response).to have_http_status(:not_found)
    end
  end
end
