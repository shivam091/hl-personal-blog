# encoding: UTF-8

require "rails_helper"

RSpec.describe "Search Console generative AI performance", type: :request do
  around { |example|
    travel_to(Time.zone.local(2026, 10, 12, 9)) { example.run }
  }

  let(:stats) { Google::SearchConsole::GenerativeAiStat }

  it "explains how to get figures in before any upload" do
    get google_search_console_generative_ai_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Export › Download Excel")
    expect(Nokogiri::HTML5(response.body).css("input[type=file][name=file]")).not_to be_empty
  end

  it "keeps an upload's days and breakdowns, and shows them for the period" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}

    expect(response).to redirect_to(google_search_console_generative_ai_path)
    expect(flash[:notice]).to include("Web (text-based)", "2 new days", "0 days updated")
    expect(stats.order(date: :asc).pluck(:date, :impressions, :clicks)).to eq([[Date.new(2026, 10, 1), 3, 1], [Date.new(2026, 10, 2), 5, 1]])
    devices = Google::SearchConsole::GenerativeAiRow.where(breakdown: "devices")
    expect(devices.pluck(:search_type, :from, :to).uniq).to eq([["Web (text-based)", Date.new(2026, 10, 1), Date.new(2026, 10, 2)]])
    expect(devices.pluck(:label, :impressions, :clicks)).to contain_exactly(["Desktop", 7, 2], ["Mobile", 1, 0])

    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    page = Nokogiri::HTML5(response.body)
    expect(page.css("dl dt").map { |term| term.text.squish[/\AAI \w+/] }).to eq(["AI clicks", "AI impressions", "AI CTR"])
    expect(page.css("dl dd.text-2xl").map { |figure| figure.text.squish }).to eq(["2", "8", "25.0%"])
    # As Search Console starts, so the two read alike.
    expect(page.css("dl input[checked]").map { |box| box["value"] }).to eq(%w[clicks impressions])
    expect(page.css("section[aria-label='Figures over time'] polyline")).not_to be_empty
    expect(page.css("tbody tr:first-child td span[style]").map do |cell|
      cell["style"]
    end)
      .to eq(["color: #1d4ed8", "color: #86198f", "color: #0e8aa6"])
    expect(page.css("thead tr:first-child th").map do |heading|
      heading.text.squish
    end).to include("Clicks", "CTR")
    expect(page.css("thead tr:first-child th").map do |heading|
      heading.text.squish
    end.drop(2).first(4)).to eq(["Clicks", "Impressions", "CTR", "Share of AI"])
    expect(table_rows).to eq([["1", "/post/grid", "2", "6", "33.3%", "60.0%"], ["2", "/", "0", "4", "0.0%", "40.0%"]])
    expect(page.css("thead tr:last-child").text.squish).to include("Total 2 10 20.0% 100%")
    expect(response.body).to include("whatever period is picked")

    get google_search_console_generative_ai_breakdown_path("countries", sort: "country", direction: "desc")
    expect(table_rows.map(&:second)).to eq(["🇺🇸 US", "🇮🇳 IN"])
    expect(Nokogiri::HTML5(response.body).css("tbody td span[title]").map do |cell|
      cell["title"]
    end).to eq(["United States", "India"])
    map = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=generative-ai-countries]")
    india = map.css("svg path[data-tip]").map do |path|
      JSON.parse(path["data-tip"])
    end.find { |tip| tip["title"].include?("India") }
    expect(india["rows"].map { |row| row["value"] }.first(2)).to eq(["6", "1"])

    get google_search_console_generative_ai_breakdown_path("pages")
    expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=generative-ai-countries]")).to be_nil

    get google_search_console_generative_ai_breakdown_path("devices", sort: "clicks", direction: "asc")
    expect(table_rows.map { |row| row.values_at(1, 2, 4) }).to eq([["Mobile", "0", "0.0%"], ["Desktop", "2", "28.6%"]])
    expect(section("generative-ai-devices").css("h3").map(&:text)).to eq(["AI clicks", "AI impressions"])
  end

  # So days and rows Google exported no clicks for don't read as never
  # clicked, nor pull CTR down.
  it "leaves out clicks from an export made before Google counted them" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload(GenerativeAiExport::IMPRESSIONS_ONLY_TABS)}

    expect(stats.pluck(:clicks)).to eq([nil, nil])
    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    page = Nokogiri::HTML5(response.body)
    expect(page.css("dl dt").map { |term| term.text.squish[/\AAI \w+/] }).to eq(["AI impressions"])
    expect(page.css("thead tr:first-child th").map do |heading|
      heading.text.squish
    end).not_to include("Clicks", "CTR")
    expect(table_rows).to eq([["1", "/post/grid", "6", "60.0%"], ["2", "/", "4", "40.0%"]])

    stats.create!(
      search_type: "Web (text-based)",
      date: Date.new(2026, 10, 3),
      impressions: 2,
      clicks: 1
    )
    get google_search_console_generative_ai_breakdown_path("dates", from: "2026-10-01", to: "2026-10-11", sort: "date", direction: "asc")

    page = Nokogiri::HTML5(response.body)
    expect(page.css("dl dd.text-2xl").map { |figure| figure.text.squish }).to eq(["1", "10", "50.0%"])
    expect(table_rows.map { |row| row.values_at(2, 4) }).to eq([["—", "—"], ["—", "—"], ["1", "50.0%"]])
    expect(page.css("thead tr:last-child").text.squish).to include("Total 1 10 50.0% 100%")
  end

  it "lists the period's days on the Dates tab, each against the same day of the period compared with" do
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 9, 28),
      impressions: 10
    )
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 10, 5),
      impressions: 15
    )
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 10, 6),
      impressions: 5
    )

    get google_search_console_generative_ai_breakdown_path("dates", from: "2026-10-05", to: "2026-10-11")

    expect(table_rows.map { |row| row.first(3) }).to eq([["1", I18n.l(Date.new(2026, 10, 6)), "5 (new)"], ["2", I18n.l(Date.new(2026, 10, 5)), "15 (+50%)"]])
    expect(response.body).not_to include("whatever period is picked")
  end

  it "compares each day's clicks and CTR, and the total's, with the same days of the period compared with" do
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 9, 28),
      impressions: 10,
      clicks: 2
    )
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 10, 5),
      impressions: 15,
      clicks: 3
    )

    get google_search_console_generative_ai_breakdown_path("dates", from: "2026-10-05", to: "2026-10-11")

    expect(table_rows.map { |row| row.values_at(1, 2, 4) }).to eq([[I18n.l(Date.new(2026, 10, 5)), "3 (+50%)", "20.0% (0%)"]])
    expect(Nokogiri::HTML5(response.body).css("thead tr:last-child").text.squish).to eq("Total 3 (+50%) 15 (+50%) 20.0% (0%) 100%")
    expect(Nokogiri::HTML5(response.body).css("dl dd").map do |figure|
      figure.text.squish
    end.values_at(0, 2, 4)).to eq(["3", "15", "20.0%"])
  end

  it "lays the table out as its saved layout says, header and total kept in view" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    ListLayout.find("search_console_generative_ai").save(
      shown: %w[impressions breakdown clicks],
      hidden: %w[ctr share],
      sticky_header: "1",
      row_numbers: "0",
      sort: "impressions",
      direction: "asc"
    )

    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    page = Nokogiri::HTML5(response.body)
    expect(page.css("thead tr:first-child th").map do |heading|
      heading.text.squish
    end).to eq(["Impressions", "Page", "Clicks"])
    expect(table_rows).to eq([["4", "/", "0"], ["6", "/post/grid", "2"]])
    expect(page.at_css("thead")["class"]).to include("sticky")
    expect(page.at_css("a[href='#{edit_screen_layout_path("search_console_generative_ai")}']")).to be_present
  end

  it "shows a country Google names some unknown way by its name, rather than dropping it" do
    tabs = GenerativeAiExport::DEFAULT_TABS.merge("Countries" => [["Country", "Impressions"], ["Türkiye", 3], ["Atlantis", 1]])
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload(tabs)}

    get google_search_console_generative_ai_breakdown_path("countries")
    expect(table_rows.map(&:second)).to eq(["🇹🇷 TR", "Atlantis"])
  end

  def table_rows
    Nokogiri::HTML5(response.body).css("table tbody tr").map do |row|
      row.css("td").map { |cell| cell.text.squish }
    end
  end

  it "filters only the table's rows by name and figure, CTR worked out from each row's clicks" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}

    get google_search_console_generative_ai_breakdown_path("devices", row_label: "mob", row_label_op: "excludes")
    expect(table_rows.map(&:second)).to eq(["Desktop"])

    get google_search_console_generative_ai_breakdown_path("devices", row_ctr: "10", row_ctr_op: "lt")
    expect(table_rows.map(&:second)).to eq(["Mobile"])
    page = Nokogiri::HTML5(response.body)
    expect(page.css("a[aria-label^='Remove CTR']").map do |link|
      link["aria-label"]
    end).to eq(["Remove CTR < 10%"])
    expect(page.at_css("th a[href*='sort=impressions']")["href"]).to include("row_ctr=10", "row_ctr_op=lt")

    get google_search_console_generative_ai_breakdown_path("devices", row_impressions: "100")
    expect(table_rows).to be_empty
    expect(response.body).to include("No devices match the row filters.")
  end

  def section(id)
    Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=#{id}]")
  end

  it "counts visits from AI assistants, from Mixpanel, whether or not anything was uploaded" do
    day = Date.new(2026, 10, 5)
    store_mixpanel(day => [
      *Array.new(3) do
        mixpanel_view(day, "/post/grid", "$referring_domain" => "chatgpt.com")
      end,
      mixpanel_view(day, "/post/grid", "$referring_domain" => "www.google.com")
    ])

    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    expect(section("ai-assistant-visits").at_css("#ai-assistant-totals").text.squish).to start_with("3 visits")
    expect(section("ai-assistant-visits").text).to include("ChatGPT", "Sessions Mixpanel credits to ChatGPT")

    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11", assistants_by: "week")

    expect(section("ai-assistant-visits").at_css("select[name=assistants_by] option[selected]")["value"]).to eq("week")
    expect(section("ai-assistant-visits").at_css("[role=img]")["aria-label"]).to eq("Visits from AI assistants per week")

    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    expect(section("ai-assistant-visits").at_css("#ai-assistant-totals").text.squish).to start_with("3 visits")
  end

  # The upload names its type as Google labels it ("Web (text-based)"), while
  # synced search figures are keyed by the API's "web".
  it "charts AI impressions as a share of the synced search impressions, whatever Google calls the upload's type" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 1),
      impressions: 30
    )
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 2),
      impressions: 50
    )

    get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")

    expect(section("generative-ai-share")).not_to be_nil
  end

  it "sets each page and country beside its search impressions over the upload's days" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 1),
      page: "https://example.com/post/grid",
      page_path: "/post/grid",
      impressions: 40
    )
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 2),
      page: "https://example.com/post/grid",
      page_path: "/post/grid",
      impressions: 20
    )
    Google::SearchConsole::Stat.create!(
      date: Date.new(2026, 10, 5),
      page: "https://example.com/post/grid",
      page_path: "/post/grid",
      impressions: 500
    )
    Google::SearchConsole::CountryStat.create!(
      date: Date.new(2026, 10, 1),
      country: "IN",
      impressions: 24
    )

    get google_search_console_generative_ai_breakdown_path("pages")

    expect(table_rows).to eq([["1", "/post/grid", "2", "6", "33.3%", "60.0%", "60", "10.0%"], ["2", "/", "0", "4", "0.0%", "40.0%", "—", "—"]])
    expect(Nokogiri::HTML5(response.body).css("thead tr:last-child").text.squish).to include("Total 2 10 20.0% 100% 60 16.7%")

    get google_search_console_generative_ai_breakdown_path("countries")

    expect(table_rows.map { |row| row.drop(1) }).to eq([["🇮🇳 IN", "1", "6", "16.7%", "75.0%", "24", "25.0%"], ["🇺🇸 US", "1", "2", "50.0%", "25.0%", "—", "—"]])
  end

  it "adds to the days an earlier upload kept, and shows only the last one's breakdowns" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    later = GenerativeAiExport::DEFAULT_TABS.merge(
      "Chart" => [["Date", "Clicks", "Impressions", "CTR"], ["2026-10-02", 2, 9, 0.2222], ["2026-10-03", 0, 4, 0]],
      "Countries" => [["Country", "Clicks", "Impressions", "CTR"], ["Brazil", 1, 13, 0.0769]]
    )
    # The clock stands still here, and the later upload is told by its time.
    travel 1.minute
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload(later, filename: "later.xlsx")}

    expect(flash[:notice]).to include("1 new day", "1 day updated")
    expect(stats.order(date: :asc).pluck(:date)).to eq([Date.new(2026, 10, 1), Date.new(2026, 10, 2), Date.new(2026, 10, 3)])
    expect(stats.find_by(date: Date.new(2026, 10, 2))).to have_attributes(impressions: 9, clicks: 2)
    expect(Google::SearchConsole::GenerativeAiRow.distinct(:from)).to contain_exactly(Date.new(2026, 10, 1), Date.new(2026, 10, 2))

    get google_search_console_generative_ai_breakdown_path("countries")
    expect(table_rows.map(&:second)).to eq(["🇧🇷 BR"])
    expect(response.body).to include("covers #{I18n.l(Date.new(2026, 10, 2))} – #{I18n.l(Date.new(2026, 10, 3))}")
    page = Nokogiri::HTML5(response.body)
    expect(page.css("nav[aria-label=Upload]")).to be_empty
    expect(section("generative-ai-changes")).to be_nil
    expect(section("generative-ai-uploads")).to be_nil
  end

  # Even an older export, so what was sent last is what's shown.
  it "reads an older export uploaded after a newer one" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload}
    august = GenerativeAiExport::DEFAULT_TABS.merge("Chart" => [["Date", "Clicks", "Impressions", "CTR"], ["2026-08-30", 0, 4, 0], ["2026-08-31", 1, 6, 0.1667]])
    # The clock stands still here, and the later upload is told by its time.
    travel 1.minute
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload(august, filename: "august.xlsx")}

    expect(stats.pluck(:date)).to include(Date.new(2026, 8, 30), Date.new(2026, 8, 31), Date.new(2026, 10, 1))
    expect(Google::SearchConsole::GenerativeAiRow.latest("Web (text-based)").to).to eq(Date.new(2026, 8, 31))
  end

  it "compares with the period before once there are days from before it" do
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 9, 5),
      impressions: 10
    )
    stats.create!(
      search_type: "Web",
      date: Date.new(2026, 10, 5),
      impressions: 15
    )

    get google_search_console_generative_ai_path(from: "2026-10-05", to: "2026-10-11")

    expect(Nokogiri::HTML5(response.body).css("dl dd")[1].text.squish).to include("No earlier data")

    get google_search_console_generative_ai_path(from: "2026-10-05", to: "2026-10-11", compare: "month")

    expect(Nokogiri::HTML5(response.body).css("dl dd")[1].text.squish).to include("50")
  end

  it "keeps search types apart, offering a choice once there's more than one" do
    stats.create!(
      search_type: "Web (text-based)",
      date: Date.new(2026, 10, 5),
      impressions: 15
    )
    stats.create!(
      search_type: "Web (text-based)",
      date: Date.new(2026, 10, 6),
      impressions: 5
    )
    stats.create!(
      search_type: "Web (multimodal)",
      date: Date.new(2026, 10, 5),
      impressions: 2
    )

    get google_search_console_generative_ai_path
    page = Nokogiri::HTML5(response.body)
    expect(page.css("nav[aria-label='Search type'] a").map(&:text)).to eq(["Web (text-based)", "Web (multimodal)"])
    expect(page.css("dl dd").first.text.squish).to eq("20")

    get google_search_console_generative_ai_path(type: "Web (multimodal)")
    expect(Nokogiri::HTML5(response.body).css("dl dd").first.text.squish).to eq("2")
  end

  describe "multimodal uploads" do
    let(:days) {
      (Date.new(2026, 10, 1)..Date.new(2026, 10, 7)).map do |date|
        [date.iso8601, 1, 4, 0.25]
      end
    }

    def export(search_type, chart)
      GenerativeAiExport::DEFAULT_TABS.merge(
        "Chart" => [["Date", "Clicks", "Impressions", "CTR"], *chart],
        "Filters" => [["Filter", "Value"], ["Search type", search_type], ["Date", "Last 7 days"]]
      )
    end

    it "keeps them beside text-based, never in it, and stays on text-based" do
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload(export("Web (text-based)", days))}
      multimodal = days.map { |date, _, _, _| [date, 0, 2, 0] }
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload(export("Web (multimodal)", multimodal))}
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload(export("Web (multimodal)", multimodal))}

      expect(response).to redirect_to(google_search_console_generative_ai_path(type: "Web (multimodal)"))
      expect(stats.where(search_type: "Web (text-based)").pluck(:impressions).sum).to eq(28)
      expect(stats.where(search_type: "Web (multimodal)").pluck(:impressions).sum).to eq(14)
      expect(stats.count).to eq(14)
      rows = Google::SearchConsole::GenerativeAiRow.where(breakdown: "devices")
      expect(rows.where(search_type: "Web (multimodal)").count).to eq(2)
      expect(rows.where(search_type: "Web (text-based)").count).to eq(2)

      get google_search_console_generative_ai_path(from: "2026-10-01", to: "2026-10-11")
      page = Nokogiri::HTML5(response.body)
      expect(page.css("nav[aria-label='Search type'] a").map(&:text)).to eq(["Web (text-based)", "Web (multimodal)"])
      expect(page.css("nav[aria-label='Search type'] a[aria-current=page]").text).to eq("Web (text-based)")
      expect(page.css("dl dd.text-2xl").map { |figure| figure.text.squish }.second).to eq("28")

      get google_search_console_generative_ai_path(type: "Web (multimodal)", from: "2026-10-01", to: "2026-10-11")
      expect(Nokogiri::HTML5(response.body).css("dl dd.text-2xl").map do |figure|
        figure.text.squish
      end.second).to eq("14")
    end

    it "keeps nothing from an export whose figures match another type's day for day" do
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload(export("Web (text-based)", days))}
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload(export("Web (multimodal)", days))}

      expect(flash[:alert]).to include("match the Web (text-based) ones", "says it's Web (multimodal)")
      expect(stats.where(search_type: "Web (multimodal)").count).to eq(0)
      expect(Google::SearchConsole::GenerativeAiRow.where(search_type: "Web (multimodal)").count).to eq(0)
    end
  end

  it "keeps nothing from a file that isn't the export, and says why" do
    post google_search_console_generative_ai_path, params: {file: generative_ai_upload(GenerativeAiExport::DEFAULT_TABS.except("Devices"))}

    expect(response).to redirect_to(google_search_console_generative_ai_path)
    expect(flash[:alert]).to include("no Devices tab")
    expect(stats.count).to eq(0)
    expect(Google::SearchConsole::GenerativeAiRow.count).to eq(0)

    post google_search_console_generative_ai_path
    expect(flash[:alert]).to include("Choose the spreadsheet")
  end

  describe "the link to Search Console's own report" do
    def search_console_link
      Nokogiri::HTML5(response.body).css("a").find do |link|
        link.text.squish == "Open in Search Console"
      end
    end

    # So the link doesn't depend on whatever the local credentials hold (CI has none).
    def configure_site(site)
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:google, :search_console_site) {
        site
      }
    end

    it "opens the report's Search view for the configured property, in a new tab" do
      configure_site("sc-domain:example.com")
      post google_search_console_generative_ai_path, params: {file: generative_ai_upload}

      get google_search_console_generative_ai_path

      expect(search_console_link["href"])
        .to eq("https://search.google.com/search-console/performance/search-analytics/ai?resource_id=sc-domain%3Aexample.com")
      expect(search_console_link["target"]).to eq("_blank")
    end

    it "opens the Discover view for a Discover upload" do
      configure_site("https://example.com/")
      post google_search_console_generative_ai_path, params: {
        file: generative_ai_upload(GenerativeAiExport::DEFAULT_TABS.merge("Filters" => [["Filter", "Value"], ["Search type", "Discover"]]))
      }

      get google_search_console_generative_ai_path(type: "Discover")

      expect(search_console_link["href"])
        .to eq("https://search.google.com/search-console/performance/discover/ai?resource_id=https%3A%2F%2Fexample.com%2F")
    end

    it "isn't shown until a property is configured" do
      configure_site(nil)

      get google_search_console_generative_ai_path

      expect(search_console_link).to be_nil
    end
  end
end
