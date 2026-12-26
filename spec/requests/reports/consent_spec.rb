# encoding: UTF-8

require "rails_helper"

RSpec.describe "Consent report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def card(id)
    Nokogiri::HTML5(response.body).css("section[aria-labelledby=#{id}]").text.squish
  end

  it "says so when nothing has been recorded" do
    get reports_consent_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("No consent answers or consent-split views recorded")
  end

  context "with consent recorded" do
    before do
      ConsentChoice.collection.insert_one(
        "_id" => "2026-10-10",
        "day" => "2026-10-10",
        "countries" => {
          "GB" => {"shown" => 10, "granted" => 3, "denied" => 5}
        }
      )
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "countriesByDay" => {"2026-10-10" => {"GB" => 100}},
        "consentByDay" => {
          "2026-10-10" => {"granted" => 20, "denied" => 30, "unset" => 50}
        }
      )
    end

    it "draws the banner funnel from shown through answered to accepted" do
      get reports_consent_path

      expect(card("banner-funnel")).to include("Banner shown", "10", "Answered", "8", "Accepted", "3", "2 left without one", "5 declined")
    end

    it "shows the funnel and the views by consent state" do
      get reports_consent_path

      expect(card("banner-by-country")).to include("GB", "10", "37.5%", "Accept rate")
      section = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=banner-by-country]")
      tips = section.css("[data-chart-tooltip-target=hit]").map do |hit|
        JSON.parse(hit["data-tip"])
      end
      expect(tips.find { |tip| tip["title"].include?("United Kingdom") }["rows"].map do |row|
        row["value"]
      end).to eq(%w[10 3 5])
      expect(tips.find do |tip|
        tip["title"].include?("GB") && tip["rows"].size == 3
      end["rows"].map { |row| row["name"] }).to eq(["Accepted", "Declined", "No answer"])
      expect(card("views-by-consent")).to include("Declined", "30", "30.0%")
      donut = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=views-by-consent] svg[aria-label=\"Views by the reader's consent state\"]")
      expect(donut.css("path").size).to eq(3)
    end

    it "sets our views against Mixpanel's on the days it has synced, only once it has" do
      get reports_consent_path

      expect(card("views-against-mixpanel")).to be_empty

      mixpanel_views("/post/a", 40, date: Date.new(2026, 10, 10))
      get reports_consent_path

      expect(card("views-against-mixpanel")).to include("Our views against Mixpanel's")
      rows = Nokogiri::HTML5(response.body).css("section[aria-labelledby=views-against-mixpanel] tbody tr").map do |row|
        row.css("td").map { |cell| cell.text.squish }
      end
      expect(rows).to eq([["10 Oct, 2026", "100", "40", "60", "40.0%"]])

      get reports_consent_path(by: "week")

      expect(Nokogiri::HTML5(response.body).css("nav[aria-label=Period] a").map do |link|
        link["href"]
      end).to all(include("by=week"))
    end

    it "charts the figures the morning check watches, once a day has one, each against its usual and the line it is flagged past" do
      get reports_consent_path(from: "2026-10-10", to: "2026-10-11")

      expect(card("flag-measures")).to be_empty

      # A week of ordinary days before, so the 10th has a usual and a line to fall past.
      (Date.new(2026, 10, 3)..Date.new(2026, 10, 9)).each do |day|
        PageView.collection.update_one(
          {"_id" => "/post/b"},
          {
            "$set" => {
              "slug" => "/post/b",
              "countriesByDay.#{day.iso8601}" => {"IN" => 100}
            }
          },
          upsert: true
        )
        mixpanel_views("/post/b", 80, date: day)
      end
      mixpanel_views("/post/a", 40, date: Date.new(2026, 10, 10))
      mixpanel_synced(Date.new(2026, 10, 11))
      get reports_consent_path(from: "2026-10-10", to: "2026-10-11")

      section = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=flag-measures]")
      tip = section.css("[data-tip]").map { |hit| JSON.parse(hit["data-tip"]) }.find do |found|
        found["rows"].any? { |row| row["name"] == "Usual" }
      end
      expect(tip["rows"].to_h { |row| [row["name"], row["value"]] }).to include("On the day" => "40.0%", "Usual" => "80.0%", "Flagged past" => "56.0%")
      expect(card("flag-measures")).to include("Past the line on 1 day, last 10 Oct, 2026")
      expect(card("flag-measures")).to include(
        "Mixpanel's share of our views",
        "Banners per view the banner was due on",
        "Banners left unanswered",
        "Flagged below 70% of the usual",
        "A usual needs #{ConsentDays::MIN_BASELINE} such days"
      )
      expect(card("flag-measures")).not_to include("Tracking tag")
    end

    context "against an earlier period" do
      before do
        ConsentChoice.collection.insert_one(
          "_id" => "2026-10-03",
          "day" => "2026-10-03",
          "countries" => {
            "GB" => {"shown" => 5, "granted" => 1, "denied" => 2}
          }
        )
        PageView.collection.update_one({"_id" => "/post/a"}, {
          "$set" => {
            "consentByDay.2026-10-03" => {"granted" => 10, "denied" => 10}
          }
        })
      end

      def tile(label)
        Nokogiri::HTML5(response.body).css("dl > div").find do |tile|
          tile.at_css("dt").text.squish.start_with?(label)
        end.css("dd").text.squish
      end

      it "gives each tile its change and sets the funnel and the views by state against the period before" do
        get reports_consent_path(from: "2026-10-08", to: "2026-10-14")

        expect(tile("Banner shown")).to include("100.0%")
        expect(tile("Accepted")).to include("200.0%", "37.5% of answers")
        funnel = Nokogiri::HTML5(response.body).css("section[aria-labelledby=banner-funnel] [data-chart-tooltip-target=hit]").map do |hit|
          JSON.parse(hit["data-tip"])
        end
        expect(funnel.first["rows"].map { |row| row["value"] }).to eq(%w[10 5])
        expect(card("views-by-consent")).to include("Against 1 Oct, 2026 – 7 Oct, 2026", "10 views")
      end

      it "leaves the changes out with the comparison off" do
        get reports_consent_path(from: "2026-10-08", to: "2026-10-14", compare: "off")

        expect(tile("Banner shown")).to eq("10")
        expect(card("views-by-consent")).not_to include("Against")
      end

      it "sets the banner against another country's but leaves the views, which aren't split by country, without one" do
        ConsentChoice.collection.update_one({"_id" => "2026-10-10"}, {
          "$set" => {"countries.DE" => {"shown" => 5, "granted" => 2}}
        })

        get reports_consent_path(from: "2026-10-08", to: "2026-10-14", country: "GB", compare: "country", vs: "DE")

        expect(tile("Banner shown")).to include("100.0%")
        expect(card("views-by-consent")).not_to include("Against")
      end
    end

    it "exports the funnel as CSV" do
      get reports_consent_path(format: :csv)

      expect(response.media_type).to eq("text/csv")
      expect(CSV.parse(response.body, headers: true).map do |row|
        row["Country"]
      end).to eq(%w[GB All])
    end
  end

  context "with the finer consent states recorded" do
    before do
      ConsentChoice.collection.insert_one(
        "_id" => "2026-10-10",
        "day" => "2026-10-10",
        "countries" => {
          "GB" => {"shown" => 40, "granted" => 10, "denied" => 20}
        }
      )
      PageView.collection.insert_one(
        "_id" => "/post/a",
        "slug" => "/post/a",
        "countriesByDay" => {"2026-10-10" => {"GB" => 90, "UNKNOWN" => 10}},
        "consentByDay" => {
          "2026-10-10" => {
            "granted" => 20,
            "denied" => 30,
            "pending" => 30,
            "default" => 20
          }
        }
      )
    end

    it "splits views by the finer states" do
      get reports_consent_path(from: "2026-10-10", to: "2026-10-12")

      expect(card("views-by-consent")).to include("Banner due, not yet answered", "No banner needed")
    end

    it "shows the banner's health and the views no country was known for" do
      get reports_consent_path(from: "2026-10-10", to: "2026-10-12")

      expect(card("banner-health")).to include("Banners shown", "40", "Such views per banner", "10.0%")
    end
  end
end
