# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing AI performance", type: :request do
  def upload(csv, **params)
    file = Tempfile.new(["ai", ".csv"])
    file.write(csv)
    file.close
    post bing_ai_performance_path, params: {
      file: Rack::Test::UploadedFile.new(
        file.path,
        "text/csv",
        original_filename: "export.csv"
      ),
      **params
    }
  ensure
    file&.unlink
  end

  it "keeps the daily export's days, updating the ones already kept" do
    Bing::AiDay.create!(date: Date.new(2026, 12, 1), citations: 1)

    upload("Date,Citations,Cited pages\n2026-12-01,12,3\n2026-12-02,5,2\n")

    expect(response).to redirect_to(bing_ai_performance_path(tab: "days", from: "2026-12-01", to: "2026-12-02"))
    expect(Bing::AiDay.order(date: :asc).pluck(:citations)).to eq([12, 5])

    follow_redirect!
    expect(response.body).to include("Total citations", "17")
  end

  it "shows the new pages upload and keeps the earlier one, leaving queries alone" do
    Bing::AiCitation.create!(
      kind: "pages",
      label: "https://blog.example.com/old",
      citations: 1,
      uploaded_at: 1.day.ago
    )
    Bing::AiCitation.create!(
      kind: "queries",
      label: "css layers",
      citations: 2,
      uploaded_at: 1.day.ago
    )

    upload("Page,Citations\nhttps://blog.example.com/post/a,40\nhttps://blog.example.com/,10\n")

    expect(response).to redirect_to(bing_ai_performance_path(tab: "pages"))
    expect(Bing::AiCitation.where(kind: "pages").pluck(:label))
      .to contain_exactly("https://blog.example.com/old", "https://blog.example.com/post/a", "https://blog.example.com/")
    expect(Bing::AiCitation.where(kind: "queries").pluck(:label)).to eq(["css layers"])
    follow_redirect!
    expect(response.body).to include("/post/a", "80.0%", "50 citations in the export uploaded on")
    expect(response.body).not_to include("ai-span")
    expect(Nokogiri::HTML5(response.body).css("tbody").text).not_to include("/old")
  end

  it "says why a file isn't an export, keeping nothing" do
    upload("Name,Count\na,1\n")

    expect(flash[:alert]).to start_with("This doesn't look like an AI Performance export")
  end

  it "lays the table out as its saved layout says" do
    Bing::AiCitation.create!(
      kind: "queries",
      label: "css layers",
      citations: 9,
      topic: "CSS",
      uploaded_at: 1.day.ago
    )
    table = lambda do
      get bing_ai_performance_path(tab: "queries")
      Nokogiri::HTML5(response.body).at_css("table")
    end
    expect(table.call.css("tbody td").first(2).map { |cell| cell.text.squish }).to eq(["1", "css layers"])

    ListLayout.find("bing_ai_performance").save(shown: %w[topic label citations], hidden: %w[share intent citation_share], density: "compact", row_numbers: "0", sticky_header: "1")

    expect(table.call.css("thead th").map { |heading| heading.text.squish }).to eq(["Topic", "Grounding query", "Citations"])
    expect(table.call.css("tbody td").map { |cell| cell.text.squish }).to eq(["CSS", "css layers", "9"])
    expect(table.call["class"]).to include(ListLayoutsHelper::COMPACT_CLASS)
    expect(table.call.at_css("thead")["class"]).to include("sticky")
  end

  it "lists the latest upload's queries and exports them" do
    Bing::AiCitation.create!(
      kind: "queries",
      label: "css layers",
      citations: 9,
      intent: "Informational",
      citation_share: 0.125,
      uploaded_at: Time.zone.parse("2026-11-30 10:00")
    )

    get bing_ai_performance_path(tab: "queries")
    expect(response.body).to include("css layers", "Informational", "12.5%")

    get bing_ai_performance_path(tab: "queries", format: :csv)
    expect(CSV.parse(response.body)).to eq([
      ["Grounding query", "Citations", "Intent", "Topic", "Citation share"],
      ["css layers", "9", "Informational", nil, "0.125"]
    ])
  end
end
