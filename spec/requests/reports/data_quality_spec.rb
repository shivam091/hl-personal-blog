# encoding: UTF-8

require "rails_helper"

RSpec.describe "Data quality report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  before do
    PageView.collection.insert_one(
      "_id" => "/post/a",
      "slug" => "/post/a",
      "botsByDay" => {"2026-10-10" => 5},
      "visitorCount" => 15,
      "countriesByDay" => {"2026-10-10" => {"IN" => 40}}
    )
  end

  it "shows missing days and known gaps" do
    get reports_data_quality_path

    expect(response).to have_http_status(:ok)
    expect(page.at_css("#coverage ~ div").text).to include("27 days missing")
    expect(page.at_css("#caveats ~ ul").text.squish).to include("Bots made 5 of 20 hits (25.0%)")
    expect(page.at_css("#data-freshness")).to be_present
    expect(page.css("#bots-by-page ~ div tbody td").map { it.text.strip }).to eq(%w[/post/a 5 15 25.0%])
  end

  it "sets the blog's views against Mixpanel's, page by page, and exports the comparison" do
    mixpanel_views("/post/a", 30, date: Date.new(2026, 10, 10))
    mixpanel_views("/post/tracked", 4, date: Date.new(2026, 10, 10))

    get reports_data_quality_path

    expect(page.at_css("section[aria-labelledby=own-vs-mixpanel] p").text.squish).to include("40 counted by the blog, 34 by Mixpanel (Mixpanel sees 85.0% of them on the days it has synced)")
    expect(page.css("#page-comparison ~ div tbody tr").map do
      it.css("td").map { |cell| cell.text.squish }
    end).to eq([
      ["/post/a", "40", "30", "−25%"],
      ["/post/tracked", "0", "4", "Mixpanel only"]
    ])

    get reports_data_quality_path(format: :csv)

    expect(CSV.parse(response.body).first(2)).to eq([ViewComparison::CSV_HEADERS, ["/post/a", "40", "30", "-0.25"]])
  end

  it "sets engaged views against all views from the first day they were counted" do
    PageView.collection.update_one({"_id" => "/post/a"}, {
      "$set" => {"engagedByDay" => {"2026-10-09" => 1, "2026-10-10" => 6}}
    })

    get reports_data_quality_path(from: "2026-10-08", to: "2026-10-11")

    expect(page.at_css("section[aria-labelledby=engaged-views]").text.squish).to include("7 of 40 views were engaged", "(17.5%)")
    expect(page.css("#engagement-steps")).to be_empty
  end

  it "shows how far views got once the steps are told apart" do
    PageView.collection.update_one({"_id" => "/post/a"}, {
      "$set" => {
        "engagementByDay" => {
          "2026-10-10" => {
            "time" => 8,
            "scroll" => 6,
            "move" => 4,
            "action" => 2
          }
        }
      }
    })

    get reports_data_quality_path(from: "2026-10-08", to: "2026-10-11")

    card = page.at_css("section[aria-labelledby=engagement-steps]")
    expect(card.text.squish).to include("Steps count from 10 Oct")
    expect(card.css("tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }
    end).to eq([
      ["Open for 5 seconds", "8", "20.0%"], ["Scrolled", "6", "15.0%"], ["Moved the pointer (engaged)", "4", "10.0%"], ["Clicked, touched or typed", "2", "5.0%"]
    ])
  end

  it "switches each engaged views chart between days and weeks without the others" do
    PageView.collection.update_one({"_id" => "/post/a"}, {
      "$set" => {
        "engagementByDay" => {"2026-10-10" => {"time" => 8, "move" => 4}}
      }
    })

    get reports_data_quality_path(from: "2026-10-01", to: "2026-10-11", engaged_by: "week")

    picked = %w[own-vs-mixpanel-by engaged-by steps-by].map do |id|
      page.at_css("##{id} option[selected]")["value"]
    end
    expect(picked).to eq(%w[day week day])
  end

  it "counts the views from data centres and the automated ones left out, but not before any were flagged or for one country" do
    PageView.collection.update_one({"_id" => "/post/a"}, {
      "$set" => {
        "suspectByDay" => {"2026-10-10" => {"datacentre" => 4, "webdriver" => 2}}
      }
    })
    card = -> {
      page.at_css("section[aria-labelledby=engaged-views]").text.squish
    }

    get reports_data_quality_path(from: "2026-10-09", to: "2026-10-11")
    expect(card.call).to include("4 of 40 views came from data centres; 2 more were automated and left out of the views. First flagged on 10 Oct")

    get reports_data_quality_path(from: "2026-10-08", to: "2026-10-09")
    expect(card.call).not_to include("came from data centres")

    get reports_data_quality_path(from: "2026-10-09", to: "2026-10-11", country: "IN")
    expect(card.call).not_to include("came from data centres")
  end

  it "adds a strip for each consent tally, telling the days before it began from those it missed" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {
      "consentByDay" => {
        "2026-10-08" => {"granted" => 3},
        "2026-10-10" => {"denied" => 1}
      },
      "suspectByDay" => {"2026-10-10" => {"datacentre" => 1}}
    }})

    get reports_data_quality_path(from: "2026-10-06", to: "2026-10-11")

    strips = page.css("#coverage ~ div > div").to_h do |strip|
      [strip.at_css("p span").text.squish, strip]
    end
    expect(strips.keys).to eq(["Blog views", "Search Console", "Bing", "Yandex", "reCAPTCHA", "Consent split from 8 Oct", "Automation from 10 Oct"])
    tips = ->(name) {
      strips.fetch(name).css("[data-tip]").map do
        JSON.parse(it["data-tip"])["rows"].first["value"]
      end
    }
    expect(strips["Consent split from 8 Oct"].text).to include("2 days missing")
    expect(tips.("Consent split from 8 Oct")).to eq(["Not recorded yet", "Not recorded yet", "Has data", "Missing", "Has data", "Missing"])
    expect(strips["Automation from 10 Oct"].text).to include("Every day")
    expect(tips.("Automation from 10 Oct").last(2)).to eq(["Has data", "Nothing flagged"])
  end

  it "adds a strip for Bing, telling the days before its first figures from those it missed" do
    [8, 10].each do |day|
      Bing::Stat.create!(
        report: "site",
        date: Date.new(2026, 10, day),
        impressions: 5
      )
    end
    Bing::Stat.create!(
      report: "page",
      page: "https://blog.example.com/a",
      page_path: "/a",
      date: Date.new(2026, 10, 9),
      impressions: 5
    )

    get reports_data_quality_path(from: "2026-10-07", to: "2026-10-10")

    strip = page.css("#coverage ~ div > div").find do
      it.at_css("p span").text.squish == "Bing from 8 Oct"
    end
    expect(strip.css("[data-tip]").map do
      JSON.parse(it["data-tip"])["rows"].first["value"]
    end).to eq(["Not recorded yet", "Has data", "Missing", "Has data"])
    expect(strip.text).to include("1 day missing")
  end

  it "adds a strip for Yandex the same way" do
    [8, 10].each do |day|
      Yandex::Stat.create!(
        report: "site",
        date: Date.new(2026, 10, day),
        impressions: 5
      )
    end

    get reports_data_quality_path(from: "2026-10-07", to: "2026-10-10")

    strip = page.css("#coverage ~ div > div").find do
      it.at_css("p span").text.squish == "Yandex from 8 Oct"
    end
    expect(strip.css("[data-tip]").map do
      JSON.parse(it["data-tip"])["rows"].first["value"]
    end).to eq(["Not recorded yet", "Has data", "Missing", "Has data"])
  end

  it "says a tally wasn't recorded in the period compared with, rather than that it had every day" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"consentByDay" => {"2026-10-10" => {"granted" => 3}}}})

    get reports_data_quality_path(from: "2026-10-10", to: "2026-10-11")

    strip = page.css("#coverage ~ div > div").find do
      it.at_css("p span").text.squish == "Consent split"
    end
    expect(strip.at_css("p").text.squish).to end_with("1 day missing (new)")

    get reports_data_quality_path(from: "2026-10-10", to: "2026-10-11", compare: "off")

    strip = page.css("#coverage ~ div > div").find do
      it.at_css("p span").text.squish == "Consent split"
    end
    expect(strip.at_css("p").text.squish).not_to include("(new)")
  end

  it "shows how long pages have waited for indexing and where the feed and sitemap disagree" do
    SitemapPage.create!(
      url: "https://blog.example.com/post/old",
      last_modified_at: Time.zone.parse("2026-06-01")
    )
    FeedEntry.create!(
      url: "https://blog.example.com/post/new",
      name: "New post",
      type: "post",
      published_at: Time.zone.parse("2026-10-10"),
      last_modified_at: Time.zone.parse("2026-10-10")
    )

    get reports_data_quality_path

    expect(page.css("#index-waiting ~ div tbody td").map { it.text.squish }).to eq(["/post/old", "133"])
    card = page.at_css("#feed-vs-sitemap").parent
    expect(card.text.squish).to include("In the feed, not in the sitemap (1) New post", "Entry pages in the sitemap, not in the feed (1) /post/old")
  end

  it "keeps the country filter beside the comparison" do
    get reports_data_quality_path

    expect(page.at_css("[aria-controls=period-compare]")).to be_present
    expect(page.at_css("[aria-controls=period-country]")).to be_present
  end
end
