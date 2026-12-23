# encoding: UTF-8

require "rails_helper"

RSpec.describe "API health", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "says so when no call was made in the period" do
    get reports_api_health_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No external calls in")
  end

  it "sums up each service, linking it to its calls, and lists the errors" do
    ExternalCall.create!(
      service: "Search Console",
      http_method: "POST",
      url: "https://example.com/",
      status: 403,
      duration_ms: 120,
      error: "the server responded with status 403",
      created_at: Time.zone.parse("2026-10-10 09:00")
    )
    ExternalCall.create!(
      service: "Search Console",
      http_method: "POST",
      url: "https://example.com/",
      status: 200,
      duration_ms: 80,
      created_at: Time.zone.parse("2026-10-11 09:00")
    )

    get reports_api_health_path

    row = page.at_css("#services ~ div tbody tr")
    expect(row.css("td").map { |cell| cell.text.strip }.first(4)).to eq(["Search Console", "2", "1", "50.0%"])
    expect(row.at_css("a")["href"]).to eq(external_calls_path(service: "Search Console"))
    expect(page.at_css("#call-errors ~ div tbody").text).to include("the server responded with status 403")
  end

  it "sets each service and tile against the period before, and leaves the changes out with the comparison off" do
    ExternalCall.create!(
      service: "Search Console",
      http_method: "POST",
      url: "https://example.com/",
      status: 200,
      duration_ms: 80,
      created_at: Time.zone.parse("2026-09-01 09:00")
    )
    2.times do
      ExternalCall.create!(
        service: "Search Console",
        http_method: "POST",
        url: "https://example.com/",
        status: 200,
        duration_ms: 80,
        created_at: Time.zone.parse("2026-10-10 09:00")
      )
    end

    get reports_api_health_path

    expect(page.at_css("#period-compare")).to be_present
    expect(page.at_css("#services ~ div tbody tr td:nth-child(2)").text).to include("(+100%)")
    expect(page.css("dl dd").map(&:text).join(" ")).to include("100.0%")

    get reports_api_health_path(compare: "off")

    expect(page.at_css("#services ~ div tbody tr td:nth-child(2)").text).not_to include("(")
  end

  it "exports a row per service as CSV" do
    ExternalCall.create!(
      service: "Search Console",
      http_method: "POST",
      url: "https://example.com/",
      status: 403,
      duration_ms: 120,
      error: "the server responded with status 403",
      created_at: Time.zone.parse("2026-10-10 09:00")
    )

    get reports_api_health_path(format: :csv)

    expect(CSV.parse(response.body)).to eq([
      ["Service", "Calls", "Failed", "Failure rate", "Median (ms)", "95th percentile (ms)", "Last failure"],
      ["Search Console", "1", "1", "1.0", "120", "120", "2026-10-10T03:30:00Z"]
    ])
    expect(ExportRequest.count).to eq(1)
  end
end
