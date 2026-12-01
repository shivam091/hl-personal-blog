# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::PerformanceSyncService do
  let(:client) {
    instance_double(Yandex::ApiClient, setup_problem: nil, data_status: "OK")
  }

  def figures(date, **values)
    values.map do |field, value|
      {"date" => date, "field" => field.to_s, "value" => value}
    end
  end

  def analytics(indicator, value, statistics)
    allow(client).to receive(:post).with("query-analytics/list", hash_including(text_indicator: indicator))
      .and_return("count" => 1, "text_indicator_to_statistics" => [
        {
          "text_indicator" => {"type" => indicator, "value" => value},
          "statistics" => statistics
        }
      ])
  end

  def analytics_for(filter, indicator, value, statistics)
    allow(client).to receive(:post).with("query-analytics/list", hash_including(text_indicator: indicator, **filter))
      .and_return("count" => 1, "text_indicator_to_statistics" => [
        {
          "text_indicator" => {"type" => indicator, "value" => value},
          "statistics" => statistics
        }
      ])
  end

  # Set last, as the stubs above match filtered calls too.
  def nothing_filtered
    none = {"count" => 0, "text_indicator_to_statistics" => []}
    allow(client).to receive(:post).with("query-analytics/list", hash_including(:region_ids)).and_return(none)
    allow(client).to receive(:post).with("query-analytics/list", hash_including(:filters)).and_return(none)
  end

  def sync
    described_class.call(client: client, today: Date.new(2026, 12, 26))
  end

  before do
    allow(Blog).to receive(:url).and_return("https://blog.example.com")
    allow(client).to receive(:get).with("search-queries/all/history", hash_including(date_from: "2026-11-28", date_to: "2026-12-26"))
      .and_return("indicators" => {
        "TOTAL_SHOWS" => [
          {"date" => "2026-12-20T00:00:00.000+03:00", "value" => 12.0}
        ],
        "TOTAL_CLICKS" => [
          {"date" => "2026-12-20T00:00:00.000+03:00", "value" => 2.0}
        ],
        "AVG_SHOW_POSITION" => [
          {"date" => "2026-12-20T00:00:00.000+03:00", "value" => 8.5}
        ]
      })
    allow(client).to receive(:get).with("search-queries/all/history", hash_including(:device_type_indicator)).and_return("indicators" => {})
    analytics("URL", "/posts/grid", figures("2026-12-20", IMPRESSIONS: 9, CLICKS: 2, POSITION: 6.5, DEMAND: 40))
    analytics(
      "QUERY",
      "css grid",
      figures("2026-12-20", IMPRESSIONS: 5, CLICKS: 0, POSITION: 9, DEMAND: 30) +
        figures("2026-12-21", IMPRESSIONS: 0, CLICKS: 0, DEMAND: 30)
    )
    nothing_filtered
  end

  it "stores totals, pages and queries by day, leaving out days nothing was shown" do
    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")

    expect(Yandex::Stat.site_totals.sole).to have_attributes(date: Date.new(2026, 12, 20), clicks: 2, impressions: 12, position: 8.5, click_position: nil)
    expect(Yandex::Stat.pages.sole).to have_attributes(page: "https://blog.example.com/posts/grid", page_path: "/posts/grid", position: 6.5)
    expect(Yandex::Stat.queries.sole).to have_attributes(query: "css grid", impressions: 5, demand: 30)
  end

  it "keeps the pages' sum for a day Yandex's total falls short of, even once the pages are gone" do
    analytics("URL", "/posts/grid", figures("2026-12-20", IMPRESSIONS: 15, CLICKS: 3, POSITION: 6.5))
    nothing_filtered
    sync
    expect(Yandex::Stat.site_totals.sole).to have_attributes(clicks: 3, impressions: 15, position: 6.5)

    allow(client).to receive(:post).with("query-analytics/list", anything).and_return("count" => 0, "text_indicator_to_statistics" => [])
    sync
    expect(Yandex::Stat.site_totals.sole).to have_attributes(clicks: 3, impressions: 15)
  end

  it "updates figures Yandex revised and leaves the rest" do
    sync
    analytics("QUERY", "css grid", figures("2026-12-20", IMPRESSIONS: 6, CLICKS: 1, POSITION: 9, DEMAND: 30))
    nothing_filtered

    expect(sync.summary).to eq("0 created, 1 updated, 2 unchanged, 0 failed")
  end

  it "keeps the reports Yandex answered when one is refused" do
    allow(client).to receive(:get).with("search-queries/all/history", anything).and_raise(Yandex::ApiClient::Error, "nope")

    result = sync

    expect(result.errors).to eq(["Yandex site stats: nope"])
    expect(result.created).to eq(2)
  end

  context "when Yandex refuses the site's totals as not ready" do
    before do
      allow(client).to receive(:get).with("search-queries/all/history", anything).and_raise(Yandex::ApiClient::NotReady, "not ready")
    end

    it "adds up the pages for the days and devices while the site is new" do
      allow(client).to receive(:data_status).and_return("NOT_LOADED")
      pages = {
        "/posts/grid" => figures("2026-12-20", IMPRESSIONS: 9, CLICKS: 2, POSITION: 6) + figures("2026-12-21", IMPRESSIONS: 0, CLICKS: 0),
        "/posts/flex" => figures("2026-12-20", IMPRESSIONS: 3, CLICKS: 1, POSITION: 10) + figures("2026-12-21", IMPRESSIONS: 0, CLICKS: 0)
      }
      allow(client).to receive(:post).with("query-analytics/list", hash_including(text_indicator: "URL"))
        .and_return(
          "count" => 2,
          "text_indicator_to_statistics" => pages.map do |path, statistics|
            {"text_indicator" => {"value" => path}, "statistics" => statistics}
          end
        )
      none = {"count" => 0, "text_indicator_to_statistics" => []}
      allow(client).to receive(:post).with("query-analytics/list", hash_including(device_type_indicator: "DESKTOP")).and_return(none)
      allow(client).to receive(:post).with("query-analytics/list", hash_including(device_type_indicator: "TABLET")).and_return(none)
      nothing_filtered

      expect(sync.errors).to be_empty

      expect(Yandex::Stat.site_totals.order(date: :asc).map do |stat|
        [stat.date, stat.clicks, stat.impressions, stat.position]
      end)
        .to eq([[Date.new(2026, 12, 20), 3, 12, 7.0], [Date.new(2026, 12, 21), 0, 0, nil]])
      expect(Yandex::Stat.devices.pluck(:device).uniq).to eq(["Mobile"])
    end

    it "reports it once the site has been ready" do
      sync
      allow(client).to receive(:data_status).and_return("NOT_LOADED")

      expect(sync.errors).to eq(["Yandex site stats: not ready"])
      expect(Yandex::Stat.site_totals).to be_empty
    end
  end

  it "stores each device's totals, each country's pages, and the queries of the pages shown most" do
    allow(client).to receive(:get).with("search-queries/all/history", hash_including(device_type_indicator: "MOBILE"))
      .and_return("indicators" => {
        "TOTAL_SHOWS" => [{"date" => "2026-12-20", "value" => 4.0}]
      })
    analytics_for({device_type_indicator: "MOBILE"}, "URL", "/posts/grid", figures("2026-12-20", IMPRESSIONS: 3, CLICKS: 1))
    analytics_for({region_ids: [994]}, "URL", "/posts/grid", figures("2026-12-20", IMPRESSIONS: 3, CLICKS: 1))
    analytics_for(
      {
        filters: {
          text_filters: [
            {
              text_indicator: "URL",
              operation: "TEXT_MATCH",
              value: "/posts/grid"
            }
          ]
        }
      },
      "QUERY",
      "css grid",
      figures("2026-12-20", IMPRESSIONS: 2, CLICKS: 0)
    )

    sync

    expect(Yandex::Stat.devices.sole).to have_attributes(device: "Mobile", impressions: 4)
    expect(Yandex::Stat.countries.sole).to have_attributes(country: "IN", page_path: "/posts/grid", impressions: 3)
    expect(Yandex::Stat.query_pages.sole).to have_attributes(query: "css grid", page_path: "/posts/grid", impressions: 2)
  end

  it "says what setup is missing" do
    allow(client).to receive(:setup_problem).and_return("not connected")

    expect(sync).to be_failed
  end
end
