# encoding: UTF-8

require "rails_helper"

RSpec.describe "Content scorecard", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  before do
    %w[/post/a /post/b].each do |path|
      FeedEntry.create!(
        url: "https://blog.example.com#{path}",
        name: path.delete_prefix("/post/").upcase,
        type: "post",
        published_at: Time.zone.parse("2026-01-01"),
        last_modified_at: Time.zone.parse("2026-01-01")
      )
    end
    PageView.collection.insert_many([
      {
        "_id" => "/post/a",
        "slug" => "/post/a",
        "countriesByDay" => {"2026-10-10" => {"IN" => 50}}
      },
      {
        "_id" => "/post/b",
        "slug" => "/post/b",
        "countriesByDay" => {"2026-10-10" => {"IN" => 5}}
      }
    ])
  end

  it "shows each entry's AI impressions from the latest upload beside its measures, without ranking them" do
    get reports_content_scorecard_path
    expect(page.css("thead th").map { |th| th.text.squish }).not_to include("Google AI impressions")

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
      label: "https://blog.example.com/post/b",
      impressions: 9,
      clicks: 1
    )
    get reports_content_scorecard_path

    headings = page.css("thead th").map { |th| th.text.squish }
    expect(headings.last(3)).to eq(["Search impressions", "Google AI impressions", "Google AI clicks"])
    rows = page.css("tbody tr").map do |row|
      cells = row.css("td").map { |td| td.text.squish }
      [cells.second.first(6), *cells.last(2)]
    end
    expect(rows).to eq([["A Post", "0", "0"], ["B Post", "9", "1"]])

    get reports_content_scorecard_path(format: :csv)
    csv = CSV.parse(response.body, headers: true)
    expect(csv.map do |row|
      [row["Title"], row["Google AI impressions 2026-09-01 to 2026-09-30"]]
    end).to eq([["A", "0"], ["B", "9"]])
  end

  it "sets each entry's views against the period before, and leaves the changes out with the comparison off" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-09-01" => {"IN" => 25}}})

    get reports_content_scorecard_path

    expect(page.at_css("#period-compare")).to be_present
    expect(page.css("tbody tr").first.css("td")[3].text).to include("(+100%)")
    get reports_content_scorecard_path(format: :csv)
    expect(CSV.parse(response.body, headers: true).first["Views"]).to eq("50 (+100%)")

    get reports_content_scorecard_path(compare: "off")

    expect(page.css("tbody tr").first.css("td")[3].text).not_to include("(")
  end

  it "ranks entries best overall, keeping the order in the period links" do
    get reports_content_scorecard_path

    expect(response).to have_http_status(:ok)
    rows = page.css("tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }.first(4)
    end
    expect(rows).to eq([["1", "A Post · 1 Jan, 2026", "60%", "50"], ["2", "B Post · 1 Jan, 2026", "40%", "5"]])

    get reports_content_scorecard_path(sort: "potential")

    expect(page.at_css("nav[aria-label=Order] a[aria-current=true]").text).to eq("Most potential")
    expect(page.at_css("nav[aria-label=Period] a[href*='from=']")["href"]).to include("sort=potential")
  end

  it "exports the entries in the chosen order as CSV" do
    get reports_content_scorecard_path(format: :csv, sort: "potential")

    rows = CSV.parse(response.body)
    expect(rows.first.first(8)).to eq(["URL", "Title", "Type", "Published", "Score", "Potential", "Views", "Views rank"])
    expect(rows.drop(1).map { |row| row.values_at(0, 6) }).to match_array([["https://blog.example.com/post/a", "50"], ["https://blog.example.com/post/b", "5"]])
    expect(ExportRequest.first.detail).to include("Most potential")
  end

  it "offers the compare menu beside the country filter" do
    get reports_content_scorecard_path

    expect(page.at_css("[aria-controls=period-compare]")).to be_present
    expect(page.at_css("[aria-controls=period-country]")).to be_present
  end

  describe "consent figures" do
    def tile(label)
      page.css("#consent-kpis > div").find do |tile|
        tile.at_css("dt").text.include?(label)
      end.css("dd").map { |dd| dd.text.squish }
    end

    it "shows the banner's acceptance against the period before" do
      ConsentChoice.collection.insert_many([
        {
          "_id" => "2026-10-10",
          "day" => "2026-10-10",
          "countries" => {
            "DE" => {"shown" => 20, "granted" => 6, "denied" => 4},
            "FR" => {"granted" => 3, "denied" => 1}
          }
        },
        {
          "_id" => "2026-09-10",
          "day" => "2026-09-10",
          "countries" => {"DE" => {"shown" => 20, "granted" => 5, "denied" => 5}}
        }
      ])

      get reports_content_scorecard_path

      expect(page.at_css("#consent-kpis").css("dd span[title]").map do |span|
        span["title"]
      end).to eq(["Up from 50.0% in the period before"])
      expect(tile("Banner acceptance")).to eq(["64.3%", "28.6%"])
    end

    it "shows a dash with too few answers to judge" do
      ConsentChoice.collection.insert_one(
        "_id" => "2026-10-10",
        "day" => "2026-10-10",
        "countries" => {
          "DE" => {"shown" => 4, "granted" => 2, "denied" => 1}
        }
      )

      get reports_content_scorecard_path(compare: "off")

      expect(tile("Banner acceptance")).to eq(["—"])
    end
  end
end
