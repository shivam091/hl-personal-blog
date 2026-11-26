# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing countries and devices", type: :request do
  let(:countries) {
    %("Country","Impressions","Clicks","CTR","Avg. Position"\n"ww","322","20","6.21%","0"\n"us","2","0","0%","0"\n"br","1","0","0%","0"\n)
  }
  let(:devices) {
    %("Device","Impressions","Clicks","CTR","Avg. Position"\n"Mobile","133","2","1.5%","5.19"\n"Desktop","192","18","9.38%","4.93"\n)
  }

  def upload(csv, to:, name: "blog.example.com_Report_12_30_2026.csv")
    file = Tempfile.new(["breakdown", ".csv"])
    file.write(csv)
    file.close
    post bing_performance_upload_path(to), params: {file: Rack::Test::UploadedFile.new(
      file.path,
      "text/csv",
      original_filename: name
    )}
  ensure
    file&.unlink
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  it "lists the countries Bing doesn't name as one, counted in the totals, with no map" do
    upload(countries, to: "countries")
    follow_redirect!

    expect(page.at_css("section[aria-labelledby=countries-map]")).to be_nil
    expect(page.at_css("thead").text.squish).to include("Total 20 325 6.2%")
    expect(page.at_css("tbody").text).to include("Other countries")
    expect(page.at_css("table").text).not_to include("Average position")
  end

  it "opens the uploaded file's own tab, with a donut each for clicks and impressions" do
    upload(devices, to: "countries")

    expect(response).to redirect_to(bing_performance_breakdown_path("devices"))
    follow_redirect!
    expect(page.at_css("section[aria-labelledby=breakdown-shares]").text).to include("Mobile", "Desktop", "59.1%")
    expect(page.at_css("thead").text.squish).to include("Total 20 325 6.2% 5.0")
  end

  it "shows only the last upload, keeping the earlier one" do
    upload(devices, to: "devices")
    travel(1.minute) { upload(devices.sub("133", "200"), to: "devices") }
    get bing_performance_breakdown_path("devices")

    expect(page.at_css("tbody").text).to include("200")
    expect(page.at_css("tbody").text).not_to include("133")
    expect(Bing::BreakdownTotal.count).to eq(4)
  end

  it "keeps nothing from another file, or from none" do
    upload("Page,Citations\n/a,1\n", to: "devices")
    expect(flash[:alert]).to start_with("This doesn't look like Bing's country or device export")

    post bing_performance_upload_path("devices")
    expect(flash[:alert]).to start_with("Choose the CSV file")
    expect(Bing::BreakdownTotal.count).to eq(0)
  end

  it "charts the whole site's synced days, whatever the upload covers, and before there is one" do
    Bing::Stat.create!(
      report: "site",
      date: Date.current - 3,
      clicks: 7,
      impressions: 120
    )
    get bing_performance_breakdown_path("devices")
    expect(page.at_css("section[aria-label='Figures over time']").text.squish).to include("Total clicks", "7", "Total impressions", "120")

    upload(devices, to: "devices")
    follow_redirect!
    expect(page.at_css("section[aria-label='Figures over time'] dl").text).to include("120")
    expect(page.at_css("[data-trend-region=chart] svg")).to be_present
    expect(page.at_css("thead").text.squish).to include("Total 20 325")
  end

  it "charts the queries' weekly position for the whole site, on every tab without one of its own, and says so" do
    Bing::Stat.create!(
      report: "site",
      date: Date.new(2026, 12, 16),
      clicks: 7,
      impressions: 120
    )
    Bing::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 18),
      query: "a",
      impressions: 30,
      position: 2
    )
    Bing::Stat.create!(
      report: "query",
      date: Date.new(2026, 12, 18),
      query: "b",
      impressions: 10,
      position: 6
    )

    %w[countries devices days].each do |breakdown|
      get bing_performance_breakdown_path(breakdown, from: "2026-12-08", to: "2026-12-20", trend: "position")

      expect(page.at_css("#trend-position")["checked"]).to be_present
      expect(page.at_css("section[aria-label='Figures over time'] dl").text.squish).to include("Average position (weekly)", "3.0")
      expect(page.at_css("[role=note]").text).to include("every day of a week shows that week's figure")
    end
    expect(page.css("thead th").map { |heading| heading.text.squish }).to include("Clicks", "Impressions", "CTR")
    expect(page.at_css("thead").text).not_to include("position")
  end

  it "links to the same tab in Bing, where its export is downloaded" do
    allow(Bing::ApiClient).to receive(:site_url).and_return("https://blog.example.com/")

    %w[countries devices].each do |breakdown|
      get bing_performance_breakdown_path(breakdown)
      expect(page.css("a").find do |link|
        link.text.squish == "Open in Bing Webmaster Tools"
      end["href"])
        .to eq("https://www.bing.com/webmasters/searchperf?activeTab=#{breakdown}&siteUrl=https%3A%2F%2Fblog.example.com%2F")
    end
  end

  it "exports the last upload" do
    upload(devices, to: "devices")
    get bing_performance_breakdown_path("devices", format: :csv, sort: "label")

    expect(response.headers["Content-Disposition"]).to include("bing-devices-2026-12-30.csv")
    expect(CSV.parse(response.body).map(&:first)).to eq(%w[Device Desktop Mobile])
  end

  it "has a tab beside Bing's synced ones, on both kinds of page" do
    [bing_performance_path, bing_performance_breakdown_path("countries")].each do |path|
      get path
      expect(page.css("nav[aria-label=Breakdown] a").map(&:text)).to eq(["Pages", "Queries", "Countries", "Devices", "Days"])
    end
  end
end
