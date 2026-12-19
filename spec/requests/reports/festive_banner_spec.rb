# encoding: UTF-8

require "rails_helper"

RSpec.describe "Festive banner report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-11-12 12:00")) { example.run }
  }

  def card(id)
    Nokogiri::HTML5(response.body)
            .css("section[aria-labelledby=#{id}]")
            .text
            .squish
  end

  # By the start of the term, as the term carries its hint's text too; the
  # first match wins, so "Closed" finds its own tile before "Closed within 3s".
  def tile(label)
    Nokogiri::HTML5(response.body).css("dl > div").find do |tile|
      tile.at_css("dt").text.squish.start_with?(label)
    end.css("dd").text.squish
  end

  it "says so when nothing has been recorded" do
    get reports_festive_banner_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("No festive banner shown, closed or seen again")
  end

  context "with the banner recorded" do
    before do
      FestiveBannerDay.collection.insert_one(
        "_id" => "2026-11-08",
        "day" => "2026-11-08",
        "occasions" => {
          "diwali" => {
            "countries" => {
              "IN" => {
                "shown" => 20,
                "closed" => 8,
                "closed_fast" => 4,
                "closed_mid" => 3,
                "closed_slow" => 1,
                "closed_first_page" => 6,
                "closed_unsaved" => 2,
                "suppressed" => 5
              }
            },
            "devices" => {"mobile" => {"shown" => 20, "closed" => 8}},
            "themes" => {"soft-dark" => {"shown" => 20, "closed" => 8}},
            "pages" => {"post" => {"closed" => 8}}
          }
        }
      )
    end

    it "sums the banner up in tiles" do
      get reports_festive_banner_path(from: "2026-11-01", to: "2026-11-12")

      expect(tile("Banners shown")).to include("20")
      expect(tile("Closed")).to include("8", "40.0% of banners")
      expect(tile("Closed within 3s")).to include("4", "50.0% of closes")
      expect(tile("Seen again after closing")).to include("5")
    end

    it "breaks the banner down by occasion, country, device, theme and page" do
      get reports_festive_banner_path(from: "2026-11-01", to: "2026-11-12")

      expect(card("festive-by-occasion")).to include("Diwali", "20", "8", "40.0%", "How soon each was closed")
      expect(card("festive-by-country")).to include("IN", "20", "40.0%")
      expect(card("festive-by-device-and-theme")).to include("Mobile", "Soft dark", "40.0%")
      expect(card("festive-closed-where")).to include("Post", "8", "100.0%")
      expect(card("festive-health")).to include("Closes not saved", "2", "25.0%", "Kept open", "12")
    end

    it "says what setting banner days against others needs before Mixpanel has synced any" do
      get reports_festive_banner_path(from: "2026-11-01", to: "2026-11-12")

      expect(card("festive-against-other-days")).to include("Needs days with the banner up and days without it")
    end

    it "sets banner days against other days once Mixpanel has both" do
      mixpanel_visit(
        at: Time.zone.parse("2026-11-08 10:00"),
        pages: ["/post/a"]
      )
      mixpanel_visit(
        at: Time.zone.parse("2026-11-09 10:00"),
        pages: ["/post/a", "/post/b"]
      )
      get reports_festive_banner_path(from: "2026-11-01", to: "2026-11-12")

      expect(card("festive-against-other-days")).to include("Banner days", "Other days", "Bounce rate", "CLS p75")
    end

    it "charts the banner over time, on a map and as donuts" do
      get reports_festive_banner_path(from: "2026-11-01", to: "2026-11-12")

      body = Nokogiri::HTML5(response.body)
      labels = body.css("section svg[aria-label]").map do |svg|
        svg["aria-label"]
      end
      expect(labels).to include(
        "Festive banners shown, closed and seen again after closing, per day",
        "Festive banners closed as a share of those shown, per day",
        "Festive banners shown, by device",
        "Festive banners closed, by theme",
        "Festive banner closes, by kind of page"
      )
      country = body.at_css("section[aria-labelledby=festive-by-country]")
      expect(country.at_css("[data-controller~=map-view]")).to be_present
      expect(card("festive-by-country")).to include("Closed or kept open")
    end

    it "notes that devices, themes and pages cover every country when one is picked" do
      get reports_festive_banner_path(
        from: "2026-11-01",
        to: "2026-11-12",
        country: "IN"
      )

      expect(Nokogiri::HTML5(response.body).text.squish)
        .to include("Devices, themes and pages aren't split by country")
    end

    it "exports each occasion and the total as CSV" do
      get reports_festive_banner_path(
        format: :csv,
        from: "2026-11-01",
        to: "2026-11-12"
      )

      expect(response.media_type).to eq("text/csv")
      expect(CSV.parse(response.body, headers: true).map do |row|
        row["Occasion"]
      end).to eq(%w[Diwali All])
    end
  end
end
