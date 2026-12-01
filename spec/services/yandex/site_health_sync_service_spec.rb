# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::SiteHealthSyncService do
  let(:client) {
    instance_double(Yandex::ApiClient, setup_problem: nil, data_status: "OK")
  }
  let(:answers) do
    {
      "search-urls/in-search/history" => {
        "history" => [{"date" => "2026-12-24T00:00:00,000+0300", "value" => 40}]
      },
      "search-urls/events/history" => {
        "indicators" => {
          "APPEARED_IN_SEARCH" => [{"date" => "2026-12-24", "value" => 3}]
        }
      },
      "indexing/history" => {
        "indicators" => {
          "HTTP_2XX" => [{"date" => "2026-12-24", "value" => 9}],
          "HTTP_4XX" => [{"date" => "2026-12-24", "value" => 1}]
        }
      },
      "sqi-history" => {"points" => [{"date" => "2026-12-20", "value" => 10}]},
      "links/external/history" => {"indicators" => {"LINKS_TOTAL_COUNT" => []}},
      "summary" => {
        "sqi" => 20,
        "searchable_pages_count" => 41,
        "excluded_pages_count" => 7
      },
      "diagnostics" => {
        "problems" => {
          "NO_REGIONS" => {
            "severity" => "RECOMMENDATION",
            "state" => "PRESENT",
            "last_state_update" => nil
          }
        }
      },
      "links/external/samples" => {
        "links" => [
          {
            "source_url" => "https://a.example/x",
            "destination_url" => "https://blog.example.com/",
            "discovery_date" => "2026-12-01"
          }
        ]
      },
      "links/internal/broken/history" => {
        "indicators" => {
          "SITE_ERROR" => [{"date" => "2026-12-24", "value" => 2}],
          "DISALLOWED_BY_USER" => [{"date" => "2026-12-24", "value" => 3}]
        }
      },
      "indexing/samples" => {"count" => crawls.size, "samples" => crawls}
    }
  end

  let(:crawls) do
    [
      crawl("gone", 404, "2026-12-20"), crawl("mended", 500, "2026-12-10"), crawl("mended", 200, "2026-12-20"),
      crawl("same", 304, "2026-12-20"), crawl("moved/", 301, "2026-12-20"), crawl("moved", 200, "2026-12-21")
    ]
  end

  let(:broken) do
    {
      "SITE_ERROR" => [
        {
          "source_url" => "https://blog.example.com/post/a",
          "destination_url" => "https://blog.example.com/gone",
          "discovery_date" => "2026-12-02"
        }
      ]
    }
  end

  before do
    allow(client).to receive(:get) do |path, **params|
      if path == "links/internal/broken/samples"
        {"links" => broken.fetch(params[:indicator], [])}
      else
        answers.fetch(path)
      end
    end
  end

  def crawl(path, code, date)
    {
      "url" => "https://blog.example.com/#{path}",
      "http_code" => code,
      "access_date" => "#{date}T00:00:00,000+0300"
    }
  end

  def sync
    described_class.call(client: client, today: Date.new(2026, 12, 26))
  end

  it "leaves out what a new site has no data for without an error" do
    allow(client).to receive(:data_status).and_return("NOT_LOADED")
    allow(client).to receive(:get).with("summary").and_raise(Yandex::ApiClient::NotReady, "not ready")

    expect(sync.errors).to be_empty
    expect(Yandex::SiteProblem.count).to eq(1)
  end

  it "gathers each day's figures, leaving empty what Yandex didn't give" do
    expect(sync.errors).to be_empty

    expect(Yandex::HealthDay.find_by(date: Date.new(2026, 12, 24))).to have_attributes(in_search: 40, appeared: 3, removed: nil, crawled: 10, broken_links: 5)
    expect(Yandex::HealthDay.find_by(date: Date.new(2026, 12, 20))).to have_attributes(quality_index: 10, in_search: nil, crawled: nil)
    expect(Yandex::HealthDay.find_by(date: Date.new(2026, 12, 26))).to have_attributes(in_search: 41, excluded_pages: 7)
  end

  it "dates a problem Yandex no longer lists, and keeps links as they stand now" do
    Yandex::SiteProblem.create!(
      code: "SOFT_404",
      severity: "POSSIBLE_PROBLEM",
      state: "PRESENT"
    )
    sync

    expect(Yandex::SiteProblem.find_by(code: "SOFT_404").unlisted_on).to eq(Date.new(2026, 12, 26))
    expect(Yandex::SiteProblem.by_severity.sole).to have_attributes(code: "NO_REGIONS", found?: true)
    expect(Yandex::Backlink.all.sole).to have_attributes(source_url: "https://a.example/x", discovered_on: Date.new(2026, 12, 1))
    expect(sync.summary).to eq("0 created, 0 updated, 8 unchanged, 0 failed")
  end

  it "keeps every link from other sites Yandex once listed" do
    sync
    answers["links/external/samples"] = {
      "links" => [
        {
          "source_url" => "https://b.example/y",
          "destination_url" => "https://blog.example.com/"
        }
      ]
    }
    sync

    expect(Yandex::Backlink.pluck(:source_url)).to contain_exactly("https://a.example/x", "https://b.example/y")
  end

  it "keeps broken links with what's wrong, dates them once Yandex lists none, and lists one again if it returns" do
    sync
    expect(Yandex::BrokenLink.all.sole).to have_attributes(
      destination_url: "https://blog.example.com/gone",
      reason_label: "The page answers with an error",
      discovered_on: Date.new(2026, 12, 2)
    )

    links = broken.dup
    broken.clear
    sync
    expect(Yandex::BrokenLink.listed.count).to eq(0)
    expect(Yandex::BrokenLink.all.sole.unlisted_on).to eq(Date.new(2026, 12, 26))

    broken.merge!(links)
    sync
    expect(Yandex::BrokenLink.listed.count).to eq(1)
  end

  it "lists the addresses whose latest crawl failed or redirected until they're crawled fine, and keeps them after" do
    Yandex::CrawlProblem.create!(
      url: "https://blog.example.com/mended",
      http_status: 500
    )
    sync
    expect(Yandex::CrawlProblem.worst_first.pluck(:url, :http_status)).to eq([["https://blog.example.com/gone", 404], ["https://blog.example.com/moved/", 301]])
    expect(Yandex::CrawlProblem.find_by(http_status: 404).crawled_at).to eq(Time.utc(2026, 12, 19, 21))

    answers["indexing/samples"] = {"count" => 0, "samples" => []}
    sync
    expect(Yandex::CrawlProblem.unmended.count).to eq(2)

    answers["indexing/samples"] = {
      "count" => 1,
      "samples" => [crawl("gone", 200, "2026-12-25")]
    }
    sync
    expect(Yandex::CrawlProblem.worst_first.pluck(:url)).to eq(["https://blog.example.com/moved/"])
    expect(Yandex::CrawlProblem.count).to eq(3)
  end

  it "keeps what Yandex answered when the rest has no data yet, saying so once" do
    allow(client).to receive(:get) do |path, **|
      if %w[diagnostics links/external/samples].include?(path)
        answers.fetch(path)
      else
        raise(Yandex::ApiClient::Error, "no data yet")
      end
    end

    result = sync

    expect(result.errors).to eq(["Yandex pages in search: no data yet"])
    expect(result.created).to eq(2)
  end
end
