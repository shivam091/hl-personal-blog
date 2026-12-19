# encoding: UTF-8

require "rails_helper"

RSpec.describe "Country report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  before do
    PageView.collection.insert_one(
      "_id" => "/post/a",
      "slug" => "/post/a",
      "countriesByDay" => {
        "2026-10-10" => {"IN" => 200, "US" => 40, "DE" => 120}
      }
    )
    PageLike.collection.insert_one(
      "_id" => "/post/a",
      "slug" => "/post/a",
      "likeCount" => 13,
      "countriesByDay" => {"2026-10-10" => {"IN" => 4, "DE" => 9}}
    )
  end

  def countries
    Nokogiri::HTML5(response.body).css("#country-table tbody tr td:first-child").map do |td|
      td.text.squish
    end
  end

  it "reads a country with no activity as zero in the map's tooltip, like one with some" do
    get reports_countries_path

    page = Nokogiri::HTML5(response.body)
    tip = ->(title) {
      JSON.parse(page.css("section[aria-labelledby=country-map] svg path[data-tip]").map do |path|
        path["data-tip"]
      end.find { |data| data.include?(title) })["rows"].map do |row|
        [row["name"], row["value"]]
      end
    }
    expect(tip.("Brazil").map(&:first)).to eq(tip.("India").map(&:first))
    expect(tip.("Brazil")).to include(["Likes", "0"], ["Subscribers", "0"], ["Messages", "0"])
  end

  it "shows each country's AI impressions from the latest upload, once there is one" do
    Google::SearchConsole::GenerativeAiStat.create!(
      search_type: "Web",
      date: Date.new(2026, 9, 1),
      impressions: 9
    )
    Google::SearchConsole::GenerativeAiRow.create!(
      search_type: "Web",
      from: Date.new(2026, 9, 1),
      to: Date.new(2026, 9, 30),
      breakdown: "countries",
      label: "India",
      country: "IN",
      impressions: 9
    )

    get reports_countries_path

    page = Nokogiri::HTML5(response.body)
    column = page.css("#country-table thead th").map { |th| th.text.squish }.index("Google AI impressions")
    expect(page.css("#country-table tbody tr").map do |row|
      [row.css("td").first.text.squish, row.css("td")[column].text.squish]
    end)
      .to eq([["🇮🇳 IN", "9"], ["🇩🇪 DE", "0"], ["🇺🇸 US", "0"]])
    # Uploaded without clicks, which isn't the same as nobody clicking.
    expect(page.css("#country-table tbody tr").map { |row| row.css("td")[column + 1].text.squish }.uniq).to eq(["—"])

    get reports_countries_path(format: :csv)
    csv = CSV.parse(response.body, headers: true)
    expect(csv.map do |row|
      [row["Country"], row["Google AI impressions 2026-09-01 to 2026-09-30"]]
    end).to eq([%w[IN 9], %w[DE 0], %w[US 0]])
  end

  it "sets each country's search clicks and Mixpanel views against the period before, and leaves them out with the comparison off" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-01" => {"IN" => 20}}})
    Google::SearchConsole::Stat.create!(
      search_type: "web",
      page: "https://example.com/post/a",
      page_path: "/post/a",
      date: Date.new(2026, 8, 1)
    )
    [[Date.new(2026, 10, 10), 10], [Date.new(2026, 9, 1), 5]].each do |date, clicks|
      Google::SearchConsole::CountryStat.create!(
        search_type: "web",
        date: date,
        country: "IN",
        clicks: clicks,
        impressions: 20
      )
    end
    store_mixpanel(
      Date.new(2026, 8, 1) => [mixpanel_view(Date.new(2026, 8, 1), "/post/a")],
      Date.new(2026, 9, 1) => Array.new(10) do
        mixpanel_view(Date.new(2026, 9, 1), "/post/a")
      end,
      Date.new(2026, 10, 10) => Array.new(20) do
        mixpanel_view(Date.new(2026, 10, 10), "/post/a")
      end + [mixpanel_view(Date.new(2026, 10, 10), "/post/a", country: "DE")]
    )

    get reports_countries_path

    page = Nokogiri::HTML5(response.body)
    headings = page.css("#country-table thead th").map { |th| th.text.squish }
    cells = page.css("#country-table tbody tr:first-child td").map do |td|
      td.text.squish
    end
    expect(cells[headings.index("Google clicks")]).to include("10", "+100%")
    expect(cells[headings.index("Mixpanel views")]).to include("20", "+100%")
    tip = ->(title) {
      JSON.parse(page.css("section[aria-labelledby=country-map] svg path[data-tip]").map do |path|
        path["data-tip"]
      end.find { |data| data.include?(title) })["rows"].map do |row|
        [row["name"], row["value"]]
      end
    }
    expect(tip.("Germany")).to include(["Mixpanel views", "1"])
    expect(tip.("Brazil")).to include(["Mixpanel views", "0"])

    get reports_countries_path(compare: "off")

    cells = Nokogiri::HTML5(response.body).css("#country-table tbody tr:first-child td").map do |td|
      td.text.squish
    end
    expect(cells[headings.index("Google clicks")]).to eq("10")
  end

  describe "bots" do
    def store_bots(sources)
      PageView.collection.update_one({"_id" => "/post/a"}, {
        "$set" => {
          "botsByDay" => {"2026-10-10" => 7},
          "botSourcesByDay" => {"2026-10-10" => sources}
        }
      })
    end

    it "shows which bots hit each page and from where, and sorts countries by them" do
      store_bots("Googlebot|US" => 4, "AhrefsBot|FR" => 1)

      get reports_countries_path(sort: "bots")

      page = Nokogiri::HTML5(response.body)
      column = page.css("#country-table thead th").map { |th| th.text.squish }.index("Bot hits")
      expect(page.css("#country-table tbody tr").map do |row|
        [row.css("td").first.text.squish, row.css("td")[column].text.squish]
      end.first).to eq(["🇺🇸 US", "4"])
      expect(page.at_css("section[aria-labelledby=bot-names]").text.squish).to include("Googlebot 4", "AhrefsBot 1")
      expect(page.at_css("section[aria-labelledby=bot-countries]").text.squish).to include("🇫🇷 FR 1")
      table = page.at_css("section[aria-labelledby=bots-by-page] table")
      expect(table.css("thead th").map { |th| th.text.squish }).to eq(["Page", "🇺🇸 US", "🇫🇷 FR"])
      tip = JSON.parse(table.at_css("tbody [data-tip]")["data-tip"])
      expect(tip["rows"].map { |row| row.values_at("name", "value") }).to eq([%w[Googlebot 4]])
      expect(response.body).to include("2 more hits came before names and countries were recorded")

      get reports_countries_path(format: :csv)
      expect(CSV.parse(response.body, headers: true).to_h do |row|
        [row["Country"], row["Bot hits"]]
      end).to eq("IN" => "0", "DE" => "0", "US" => "4")
    end

    it "says why there's nothing to name before the first is recorded, and shows nothing without bots" do
      store_bots({})
      get reports_countries_path
      expect(response.body).to include("7 more hits came before names and countries were recorded")
      expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=bots-by-page]")).to be_nil

      PageView.collection.update_one({"_id" => "/post/a"}, {
        "$unset" => {"botsByDay" => "", "botSourcesByDay" => ""}
      })
      get reports_countries_path
      expect(response.body).not_to include("bot-names", "Bot hits")
    end
  end

  it "lists every country busiest first" do
    get reports_countries_path

    expect(response).to have_http_status(:ok)
    expect(countries).to eq(["🇮🇳 IN", "🇩🇪 DE", "🇺🇸 US"])
    expect(response.body).to include("7.5%")
  end

  it "sorts by a rate, leaving countries with too few views last" do
    get reports_countries_path(sort: "like_rate", direction: "desc")

    expect(countries).to eq(["🇩🇪 DE", "🇮🇳 IN", "🇺🇸 US"])
  end

  it "narrows to the chosen country" do
    get reports_countries_path(country: "DE")

    expect(countries).to eq(["🇩🇪 DE"])
  end

  it "narrows the table to several ticked countries, keeping them ticked, in the export, and on the period links" do
    get reports_countries_path(country: %w[us de])

    expect(countries).to eq(["🇩🇪 DE", "🇺🇸 US"])
    page = Nokogiri::HTML5(response.body)
    expect(page.css("#period-country-menu input[type=checkbox][checked]").map do |box|
      box["value"]
    end).to contain_exactly("DE", "US")
    expect(page.at_css("[data-multi-select-target=summary]").text.squish).to eq("2 countries")
    expect(page.css("#period-country-menu form input[type=hidden][name='country[]']")).to be_empty
    expect(page.at_css("#period-country-menu a[aria-current]")).to be_nil
    expect(page.at_css("#period-country-menu a")["href"]).to eq(reports_countries_path)
    expect(page.css("section[aria-labelledby=country-map] svg path[data-tip]").map do |path|
      path["data-tip"]
    end.join).to include("India")
    expect(page.at_css("a[href*='countries.csv']")["href"]).to include("country%5B%5D=DE", "country%5B%5D=US")
    expect(page.css("a[href*='country%5B%5D=DE'][href*='country%5B%5D=US']")).not_to be_empty

    get reports_countries_path(format: :csv, country: %w[DE US])
    expect(CSV.parse(response.body).drop(1).map(&:first)).to eq(%w[DE US])
  end

  it "exports the rows as CSV" do
    get reports_countries_path(format: :csv)

    expect(response.media_type).to eq("text/csv")
    rows = CSV.parse(response.body)
    expect(rows.first).to eq(BlogStats::FUNNEL_CSV_HEADERS)
    expect(rows.second).to eq(["IN", "200 (new)", "4 (new)", "0.02", "0 (–)", "0.0", "0 (–)", nil, nil, nil, nil, nil, nil, nil])
    expect(ExportRequest.count).to eq(1)
  end

  it "adds Google's columns once they've synced" do
    Google::SearchConsole::Stat.create!(
      search_type: "web",
      date: Date.new(2026, 10, 10),
      clicks: 1,
      impressions: 1
    )
    Google::SearchConsole::CountryStat.create!(
      search_type: "web",
      date: Date.new(2026, 10, 10),
      country: "IN",
      clicks: 9,
      impressions: 20
    )

    get reports_countries_path

    headings = Nokogiri::HTML5(response.body).css("#country-table thead th").map do |th|
      th.text.strip
    end
    expect(headings).to include("Google clicks")
    expect(headings).not_to include("Mixpanel views")
    expect(Nokogiri::HTML5(response.body).at_css("#country-table tbody tr").css("td")[7].text.squish).to eq("9")
  end

  it "adds Yandex's clicks by country once it has synced" do
    Yandex::Stat.create!(
      report: "country",
      date: Date.new(2026, 10, 10),
      country: "IN",
      page_path: "/post/a",
      clicks: 6,
      impressions: 20
    )

    get reports_countries_path

    table = Nokogiri::HTML5(response.body).at_css("#country-table")
    headings = table.css("thead th").map { |th| th.text.squish }
    expect(table.at_css("tbody tr").css("td")[headings.index("Yandex clicks")].text.squish).to eq("6")
    expect(table.at_css("tbody tr").css("td")[headings.index("Yandex impressions")].text.squish).to eq("20")
  end

  it "sets Bing's uploaded figures beside Google's, naming the day they're from" do
    {"IN" => [2, 30], "FR" => [1, 7], "ZZ" => [5, 90]}.each do |code, (clicks, impressions)|
      Bing::BreakdownTotal.create!(
        kind: "countries",
        label: code,
        clicks: clicks,
        impressions: impressions,
        exported_on: Date.new(2026, 10, 1),
        uploaded_at: Time.zone.parse("2026-10-02 10:00")
      )
    end

    get reports_countries_path

    page = Nokogiri::HTML5(response.body)
    headings = page.css("#country-table thead th")
    names = headings.map { |th| th.text.squish }
    india = page.at_css("#country-table tbody tr").css("td").map do |td|
      td.text.squish
    end
    expect(names.zip(india).to_h).to include("Bing clicks" => "2", "Bing impressions" => "30")
    expect(headings[names.index("Bing clicks")]["title"]).to include("1 Oct, 2026", "5 clicks and 90 impressions under no country")
    tip = page.css("section[aria-labelledby=country-map] [data-tip]").map do |path|
      path["data-tip"]
    end.find { |data| data.include?("France") }
    expect(JSON.parse(tip)["rows"]).to include("name" => "Bing impressions, uploaded 1 Oct, 2026", "value" => "7")

    get reports_countries_path(format: :csv)
    expect(CSV.parse(response.body, headers: true).first.to_h).to include(
      "Bing clicks uploaded 2026-10-01" => "2",
      "Bing impressions uploaded 2026-10-01" => "30"
    )
  end

  it "shows each country's change against the period before, or against the compared country" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-10" => {"IN" => 100}}})

    get reports_countries_path
    india = Nokogiri::HTML5(response.body).at_css("#country-table tbody tr")
    expect(india.css("td")[1].text.squish).to eq("200 (+100%)")

    get reports_countries_path(compare: "country", vs: "US", country: "DE")
    germany = Nokogiri::HTML5(response.body).at_css("#country-table tbody tr")
    expect(germany.css("td")[1].text.squish).to eq("120 (+200%)")
    expect(germany.css("td")[1].at_css("span[title]")["title"]).to include("in", "US")

    get reports_countries_path(compare: "off")
    expect(Nokogiri::HTML5(response.body).at_css("#country-table tbody tr").css("td")[1].text.squish).to eq("200")
  end

  describe "pages by country" do
    def section
      Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=pages-by-country]")
    end

    def rows
      section.css("tbody tr").to_h do |row|
        [
          row.at_css("th").text.squish,
          row.css("td").map { |cell| cell.text.squish }
        ]
      end
    end

    def tip(title)
      tips = section.css("[data-tip]").map do |cell|
        JSON.parse(cell["data-tip"])
      end
      tips.find { |data| data["title"].include?(title) }["rows"].to_h do |row|
        [row["name"], row["value"]]
      end
    end

    it "lists every sitemap page, read or not, with each country's views" do
      SitemapPage.create!(
        url: "https://blog.example.com/tag/css",
        last_modified_at: Time.zone.parse("2026-10-01")
      )

      get reports_countries_path(pages: "all")

      expect(section.css("thead th").map { |th| th.text.squish }).to eq(["Page", "🇮🇳 IN", "🇩🇪 DE", "🇺🇸 US"])
      expect(rows).to eq("/post/a" => %w[200 120 40], "/tag/css" => %w[0 0 0])
    end

    it "leaves out pages and countries nobody viewed until all are asked for" do
      SitemapPage.create!(
        url: "https://blog.example.com/tag/css",
        last_modified_at: Time.zone.parse("2026-10-01")
      )

      get reports_countries_path(country: %w[DE US])

      expect(rows).to eq("/post/a" => %w[120 40])
      expect(section.text.squish).to include("1 of 2 pages and 2 of 2 countries had views")
      link = section.at_css("a[href*='pages=all']")
      expect(link.text).to eq("Show all")
      expect(link["href"]).to include("DE", "US", "#pages-by-country")
    end

    it "reads a cell's other figures in its tooltip, with a country only seen in search last" do
      Google::SearchConsole::Stat.create!(
        search_type: "web",
        date: Date.new(2026, 10, 10),
        clicks: 1,
        impressions: 1
      )
      {"IN" => 9, "FR" => 0}.each do |code, clicks|
        Google::SearchConsole::CountryStat.create!(
          search_type: "web",
          date: Date.new(2026, 10, 10),
          country: code,
          page: "https://blog.example.com/post/a",
          page_path: "/post/a",
          clicks: clicks,
          impressions: 20,
          position: 4.2
        )
      end
      store_mixpanel(Date.new(2026, 10, 10) => [mixpanel_view(Date.new(2026, 10, 10), "/post/a")])
      NewsletterSubscriber.create!(
        email: "a@example.com",
        country: "IN",
        source_page: "/post/a",
        subscribed_at: Time.zone.parse("2026-10-10")
      )

      get reports_countries_path(compare: "off", pages: "all")

      expect(rows["/post/a"]).to eq(%w[200 120 40 0])
      expect(tip("IN")).to eq(
        "Views" => "200",
        "Likes" => "4",
        "Sign-ups" => "1",
        "Mixpanel views" => "1",
        "Google clicks" => "9",
        "Google impressions" => "20",
        "Google position" => "4.2"
      )
      expect(tip("FR")).to include("Views" => "0", "Google impressions" => "20")
    end

    it "counts a sign-up the blog couldn't place under Unknown" do
      NewsletterSubscriber.create!(
        email: "a@example.com",
        country: "UNKNOWN",
        source_page: "/post/a",
        subscribed_at: Time.zone.parse("2026-10-10")
      )

      get reports_countries_path(compare: "off", pages: "all")

      expect(section.css("thead th").map(&:text)).to include("Unknown")
      expect(section.text).not_to include("UNKNOWN")
    end

    it "narrows to the ticked countries" do
      get reports_countries_path(country: %w[DE US])

      expect(rows).to eq("/post/a" => %w[120 40])
    end
  end

  describe "the banner's answers" do
    before do
      ConsentChoice.collection.insert_many([
        {
          "_id" => "2026-10-10",
          "day" => "2026-10-10",
          "countries" => {"DE" => {"shown" => 14, "granted" => 6, "denied" => 4}}
        },
        {
          "_id" => "2026-10-11",
          "day" => "2026-10-11",
          "countries" => {
            "DE" => {"shown" => 2},
            "US" => {"shown" => 3, "granted" => 1}
          }
        },
        {
          "_id" => "2025-08-01",
          "day" => "2025-08-01",
          "countries" => {"IN" => {"shown" => 50, "granted" => 50}}
        }
      ])
    end

    def cells(country)
      row = Nokogiri::HTML5(response.body).css("#country-table tbody tr").find do |tr|
        tr.at_css("td").text.include?(country)
      end
      row.css("td").map { |td| td.text.squish }
    end

    it "shows banners and an accept rate for countries asked, and a dash for the rest or too few answers" do
      get reports_countries_path

      headings = Nokogiri::HTML5(response.body).css("#country-table thead th")
      banners = headings.find { |th| th.text.strip == "Banners" }
      expect(banners["title"]).to include("EEA, UK and Switzerland")
      expect(cells("DE")[-3..-2]).to eq(["16", "60.0%"])
      expect(cells("US")[-3..-2]).to eq(["3", "—"])
      expect(cells("IN")[-3..-2]).to eq(["—", "—"])
    end

    it "sorts by banners, leaving countries without any last" do
      get reports_countries_path(sort: "banners", direction: "desc")

      expect(countries).to eq(["🇩🇪 DE", "🇺🇸 US", "🇮🇳 IN"])
    end

    it "exports them" do
      get reports_countries_path(format: :csv)

      csv = CSV.parse(response.body, headers: true)
      expect(csv.map do |row|
        [row["Country"], row["Banners"], row["Accept rate"]]
      end).to eq([["IN", nil, nil], ["DE", "16", "0.6"], ["US", "3", nil]])
    end

    it "leaves the columns out when no banner was recorded in the period" do
      ConsentChoice.collection.delete_many({})

      get reports_countries_path

      expect(countries).to eq(["🇮🇳 IN", "🇩🇪 DE", "🇺🇸 US"])
      expect(response.body).not_to include("Accept rate")
    end
  end
end
