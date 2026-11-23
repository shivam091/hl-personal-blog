# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing AI performance", type: :request do
  def upload(csv, **params)
    file = Tempfile.new(["ai", ".csv"])
    file.write(csv)
    file.close
    post bing_ai_performance_path, params: {file: Rack::Test::UploadedFile.new(file.path, "text/csv", original_filename: "export.csv"), **params}
  ensure
    file&.unlink
  end

  it "keeps the daily export's days, replacing the ones it covers" do
    Bing::AiDay.create!(date: Date.new(2026, 12, 1), citations: 1)

    upload("Date,Citations,Cited pages\n2026-12-01,12,3\n2026-12-02,5,2\n")

    expect(response).to redirect_to(bing_ai_performance_path(tab: "days", from: "2026-12-01", to: "2026-12-02"))
    expect(Bing::AiDay.order(date: :asc).pluck(:citations)).to eq([12, 5])

    follow_redirect!
    expect(response.body).to include("Total citations", "17")
  end

  it "keeps pages under the dates given, replacing an earlier upload of them" do
    Bing::AiCitation.create!(kind: "pages", from: Date.new(2026, 11, 1), to: Date.new(2026, 11, 30), label: "https://blog.example.com/old", citations: 1)

    upload("Page,Citations\nhttps://blog.example.com/post/a,40\nhttps://blog.example.com/,10\n", from: "2026-11-01", to: "2026-11-30")

    expect(Bing::AiCitation.where(kind: "pages").pluck(:label)).to contain_exactly("https://blog.example.com/post/a", "https://blog.example.com/")
    follow_redirect!
    expect(response.body).to include("/post/a", "80.0%", "50 citations")
  end

  it "asks for the dates a pages or queries export covers" do
    upload("Grounding query,Citations\ncss,3\n")

    expect(flash[:alert]).to eq("Give the dates this export covers, as picked in AI Performance before exporting it.")
    expect(Bing::AiCitation.count).to eq(0)
  end

  it "says why a file isn't an export, keeping nothing" do
    upload("Name,Count\na,1\n")

    expect(flash[:alert]).to start_with("This doesn't look like an AI Performance export")
  end

  it "lists a span's queries and exports them" do
    Bing::AiCitation.create!(kind: "queries", from: Date.new(2026, 11, 1), to: Date.new(2026, 11, 30), label: "css layers", citations: 9,
      intent: "Informational", citation_share: 0.125)

    get bing_ai_performance_path(tab: "queries")
    expect(response.body).to include("css layers", "Informational", "12.5%")

    get bing_ai_performance_path(tab: "queries", format: :csv)
    expect(CSV.parse(response.body)).to eq([
      ["Grounding query", "Citations", "Intent", "Topic", "Citation share", "From", "To"],
      ["css layers", "9", "Informational", nil, "0.125", "2026-11-01", "2026-11-30"]
    ])
  end
end
