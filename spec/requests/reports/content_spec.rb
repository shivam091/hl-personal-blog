# encoding: UTF-8

require "rails_helper"

RSpec.describe "Content report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  before do
    FeedEntry.create!(
      url: "https://blog.example.com/post/a",
      name: "A post",
      type: "post",
      published_at: Time.zone.parse("2026-10-01"),
      last_modified_at: Time.zone.parse("2026-10-01")
    )
    PageView.collection.insert_one(
      "_id" => "/post/a",
      "slug" => "/post/a",
      "countriesByDay" => {"2026-10-10" => {"IN" => 30}}
    )
  end

  it "compares types and follows entries from publishing to being read" do
    get reports_content_path

    expect(response).to have_http_status(:ok)
    expect(page.at_css("#by-type ~ div tbody tr").css("td").map(&:text).map(&:squish)).to eq(%w[Posts 1 1 30 30.0 0 0 0])
    expect(page.css("#seo-funnel ~ div li span.font-medium").map(&:text)).to include("Published", "Read")
  end

  it "adds Bing and Yandex to the steps, and to what isn't shown in Google, once synced" do
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 8),
      page: "https://blog.example.com/post/z",
      page_path: "/post/z",
      clicks: 1,
      impressions: 3,
      position: 5.0
    )
    Yandex::Stat.create!(
      report: "page",
      date: Date.new(2026, 10, 9),
      page_path: "/post/a",
      clicks: 1,
      impressions: 4
    )

    get reports_content_path

    expect(page.css("#seo-funnel ~ div li span.col-span-full").map(&:text)).to eq(%w[Google Yandex])
    expect(page.css("#not-in-search ~ div table tbody td").map do |cell|
      cell.text.squish
    end).to include("Yandex")
  end

  it "offers the compare menu and sets each type's figures against the period before" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-01" => {"IN" => 10}}})

    get reports_content_path

    expect(page.at_css("#period-compare")).to be_present
    expect(page.at_css("#by-type ~ div tbody tr").css("td")[3].text).to include("(+200%)")
    expect(page.at_css("#seo-funnel ~ div li:nth-child(6)").text).to include("(0%)")

    get reports_content_path(compare: "off")

    expect(page.at_css("#by-type ~ div tbody tr").text).not_to include("(")
  end

  it "sets each entry's counts against the period before in the CSV" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-01" => {"IN" => 10}}})

    get reports_content_path(format: :csv)

    expect(CSV.parse(response.body, headers: true).first["Views"]).to eq("30 (+200%)")
  end

  it "totals each type's AI impressions from the latest upload, once there is one" do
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
      label: "https://blog.example.com/post/a",
      impressions: 9,
      clicks: 2
    )

    get reports_content_path

    headings = page.css("#by-type ~ div thead th").map { |th| th.text.squish }
    expect(headings.last(2)).to eq(["Google AI impressions", "Google AI clicks"])
    expect(page.at_css("#by-type ~ div tbody tr").css("td").map(&:text).map(&:squish)).to eq(%w[Posts 1 1 30 30.0 0 0 0 9 2])
  end

  it "plots each entry's views against its age" do
    get reports_content_path

    tip = JSON.parse(page.at_css("section[aria-labelledby=decay] span[data-tip]")["data-tip"])
    expect(tip["title"]).to eq("A post")
    expect(tip["rows"].map { |row| row["value"] }).to eq(["30", "1 Oct, 2026", "Post"])
  end

  it "plots six months of age unless another span is picked" do
    get reports_content_path

    expect(page.at_css("select#decay-months option[selected]")["value"]).to eq("6")
    expect(page.at_css("section[aria-labelledby=decay]").text.squish).to include("over its first 6 months")

    get reports_content_path(decay_months: "12")
    expect(page.at_css("select#decay-months option[selected]")["value"]).to eq("12")
    expect(page.at_css("section[aria-labelledby=decay]").text.squish).to include("over its first 12 months")

    get reports_content_path(decay_months: "7")
    expect(page.at_css("select#decay-months option[selected]")["value"]).to eq("6")
  end

  it "ranks tags by views per entry" do
    css = Tag.create!(name: "css")
    FeedEntry.find("https://blog.example.com/post/a").update!(tags: [css])

    get reports_content_path

    bar = JSON.parse(page.at_css("#tags ~ div li [data-tip]")["data-tip"])
    expect([bar["title"], bar["rows"].first["value"]]).to eq(["css", "30"])
  end

  def calendar
    page.at_css("section[aria-labelledby=calendar]")
  end

  def gaps_card
    page.at_css("section[aria-labelledby=gaps]")
  end

  it "marks each day of the last twelve months with what was published on it" do
    get reports_content_path

    days = calendar.css("[data-tip]").map do |cell|
      JSON.parse(cell["data-tip"])
    end
    expect(days.size).to eq(346)
    published = days.find { |day| day["title"] == "Thu, 1 Oct, 2026" }
    expect(published["rows"]).to eq([
      {"value" => "1", "name" => "Entry"},
      {"value" => "Post", "name" => "A post"}
    ])
    expect(calendar.text.squish).to include("1 entry on 1 day since 1 Nov, 2025")
  end

  it "labels every month of the calendar, the first included" do
    get reports_content_path

    labels = calendar.css(".grid > span.h-4").map(&:text).compact_blank
    expect(labels).to eq(%w[Nov Dec Jan Feb Mar Apr May Jun Jul Aug Sep Oct])
  end

  it "narrows the calendar to one type of entry" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/tip",
      name: "A tip",
      type: "snippet",
      published_at: Time.zone.parse("2026-10-05"),
      last_modified_at: Time.zone.parse("2026-10-05")
    )

    get reports_content_path(calendar_type: "snippet")

    expect(page.css("#calendar-type option").map do |option|
      [option.text, option["selected"].present?]
    end)
      .to eq([
        ["All entries", false],
        ["Posts", false],
        ["Tutorials", false],
        ["Snippets", true],
        ["Series", false],
        ["Projects", false],
        ["Goodies", false]
      ])
    titles = calendar.css("[data-tip]").map do |cell|
      JSON.parse(cell["data-tip"])
    end.reject { |day| day["rows"].first["value"] == "0" }.map do |day|
      day["title"]
    end
    expect(titles).to eq(["Mon, 5 Oct, 2026"])
    expect(calendar.text.squish).to include("1 snippet on 1 day since 1 Nov, 2025. Only snippets, whatever the period.")

    get reports_content_path(calendar_type: "$where")
    expect(calendar.text.squish).to include("2 entries on 2 days since 1 Nov, 2025. Every entry")
  end

  it "explains each of the days between entries figures" do
    get reports_content_path

    hints = gaps_card.css("[role=tooltip]").map { |hint| hint.text.squish }
    expect(hints.size).to eq(5)
    expect(hints.last).to include("drops to 0 only once a whole week passes")
  end

  it "charts the waits between publishing days, with the longest gap and streaks" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/z",
      name: "Z post",
      type: "post",
      published_at: Time.zone.parse("2026-09-21"),
      last_modified_at: Time.zone.parse("2026-09-21")
    )

    get reports_content_path

    card = gaps_card
    figures = card.css("dl > div").map do |figure|
      figure.dup.tap { |copy| copy.css("[role=tooltip]").each(&:remove) }.text.squish
    end
    expect(figures).to eq([
      "Since the last entry 11 days 1 Oct, 2026",
      "Typical gap 10 days The median wait",
      "Longest gap 10 days 21 Sep, 2026 – 1 Oct, 2026",
      "Longest streak 2 weeks From the week of 21 Sep, 2026",
      "Current streak 0 weeks With an entry every week"
    ])
    bar = JSON.parse(card.at_css("g[data-tip]")["data-tip"])
    expect([bar["title"], bar["rows"].first["value"]]).to eq(["Day 1", "10"])
  end

  it "narrows the days between entries to one type of entry" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/tip",
      name: "A tip",
      type: "snippet",
      published_at: Time.zone.parse("2026-10-05"),
      last_modified_at: Time.zone.parse("2026-10-05")
    )

    get reports_content_path(gaps_type: "snippet")

    card = gaps_card
    expect(page.css("#gaps-type option").map do |option|
      [option.text, option["selected"].present?]
    end)
      .to eq([
        ["All entries", false],
        ["Posts", false],
        ["Tutorials", false],
        ["Snippets", true],
        ["Series", false],
        ["Projects", false],
        ["Goodies", false]
      ])
    expect(card.at_css("dl > div dd").text.squish).to eq("7 days")
    expect(card.text.squish).to include("No two publishing days in the last year", "Only snippets, whatever the period.")

    get reports_content_path(gaps_type: "tutorial")
    expect(gaps_card.text.squish).to include("No tutorials published yet.")

    get reports_content_path(gaps_type: "$where")
    expect(gaps_card.text.squish).to include("Every entry, whatever the period.")
  end

  it "ranks categories by views per entry, holding back clicks until Search Console has synced" do
    web = Category.create!(name: "Web")
    FeedEntry.find("https://blog.example.com/post/a").update!(categories: [web])

    get reports_content_path

    bar = JSON.parse(page.at_css("#categories ~ div li [data-tip]")["data-tip"])
    expect([bar["title"], bar["rows"].first["value"]]).to eq(["Web", "30"])
    expect(page.css("#categories ~ div tbody tr td").map do |cell|
      cell.text.strip
    end).to eq(["Web", "1", "30", "—", "—", "—", "—"])
  end

  it "shows how long after publishing entries were updated" do
    FeedEntry.find("https://blog.example.com/post/a").update!(last_modified_at: Time.zone.parse("2026-10-05"))

    get reports_content_path

    card = page.at_css("#updates").parent
    expect(card.text.squish).to include("1 of 1 entry updated after the day they went out, typically 4 days later.")
    band = JSON.parse(card.css("li [data-tip]")[1]["data-tip"])
    expect([band["title"], band["rows"].first["value"]]).to eq(["Within a week", "1"])
    expect(card.css("tbody td").map { |cell| cell.text.strip }).to eq(["A post", "1 Oct, 2026", "5 Oct, 2026"])
  end

  it "exports every entry as CSV" do
    get reports_content_path(format: :csv)

    rows = CSV.parse(response.body)
    expect(rows.first).to eq(ContentStats::CSV_HEADERS)
    expect(rows.second.values_at(0, 2, 5, 10)).to eq(["https://blog.example.com/post/a", "post", "30", "No"])
  end

  context "with Search Console and Mixpanel figures" do
    before do
      FeedEntry.create!(
        url: "https://blog.example.com/post/b",
        name: "B post",
        type: "post",
        published_at: Time.zone.parse("2026-06-01"),
        last_modified_at: Time.zone.parse("2026-06-01")
      )
      Google::SearchConsole::Stat.create!(
        date: Date.new(2026, 10, 8),
        page: "https://blog.example.com/post/a",
        page_path: "/post/a",
        clicks: 15,
        impressions: 300,
        position: 5.0
      )
      # Half from search, three of those read long enough to count as engaged.
      at = Time.zone.parse("2026-10-08 10:00")
      30.times do |index|
        search = index < 15
        mixpanel_visit(
          at: at,
          device_id: "reader-#{index % 10}",
          source: (search ? "search" : "direct"),
          pages: [
            {
              path: "/post/a",
              seconds: (search ? (index < 3 ? 100 : 5) : 36),
              scroll: (index < 12 ? 95 : 40)
            }
          ]
        )
      end
      15.times do
        mixpanel_visit(at: at, pages: [{path: "/other", seconds: 30}], source: "search")
      end
    end

    it "lists entries not shown in search, search readers who don't stay, and how far readers get" do
      get reports_content_path

      cells = ->(id) {
        page.css("##{id} ~ div table tbody tr").map do |row|
          row.css("td").map { |td| td.text.squish }
        end
      }
      expect(cells.("not-in-search")).to eq([["B post", "Not in the sitemap", I18n.l(Date.new(2026, 6, 1))]])
      expect(cells.("search-leaks")).to eq([["A post", "15", "300", "15", "20%", "24s"]])
      expect(cells.("reading")).to eq([["A post", "30", "1m 30s", "40.0%", "—"]])
    end

    it "marks entries shown in the period before but not now as dropped out, with their earlier impressions" do
      [["/post/b", Date.new(2026, 9, 1), 40], ["/post/a", Date.new(2026, 8, 1), 5]].each do |path, date, impressions|
        Google::SearchConsole::Stat.create!(
          date: date,
          page: "https://blog.example.com#{path}",
          page_path: path,
          clicks: 1,
          impressions: impressions,
          position: 5.0
        )
      end
      PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-01" => {"IN" => 10}}})

      get reports_content_path

      card = page.at_css("#not-in-search ~ div")
      expect(card.text.squish).to include("Dropped out")
      expect(card.css("tbody tr:first-child td").map { |td| td.text.squish }.last(2).first).to eq("40")

      get reports_content_path(compare: "off")
      expect(page.at_css("#not-in-search ~ div").text).not_to include("Dropped out")

      get reports_content_path(format: :csv, export: "not-in-search")
      csv = CSV.parse(response.body, headers: true)
      expect(csv.first["Impressions before"]).to eq("40")
    end

    it "gives each category's search clicks and impressions, and its clicks per entry" do
      web = Category.create!(name: "Web")
      FeedEntry.where(:_id.in => ["https://blog.example.com/post/a", "https://blog.example.com/post/b"]).each do |entry|
        entry.update!(categories: [web])
      end

      get reports_content_path

      expect(page.css("#categories ~ div tbody tr td").map do |cell|
        cell.text.strip
      end.last(3)).to eq(["15", "300", "7.5"])
    end

    it "exports each list as CSV" do
      get reports_content_path(format: :csv, export: "not-in-search")
      expect(CSV.parse(response.body).drop(1).map(&:first)).to eq(["https://blog.example.com/post/b"])

      get reports_content_path(format: :csv, export: "search-readers")
      expect(CSV.parse(response.body).second.values_at(0, 2, 4, 7)).to eq(["https://blog.example.com/post/a", "15", "15", "Yes"])

      get reports_content_path(format: :csv, export: "reading")
      expect(CSV.parse(response.body).second).to eq(["https://blog.example.com/post/a", "A post", "30", "90.0", "0.4", nil])
    end
  end

  it "keeps the country filter beside the comparison" do
    get reports_content_path

    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("[aria-controls=period-compare]")).to be_present
    expect(page.at_css("[aria-controls=period-country]")).to be_present
  end
end
