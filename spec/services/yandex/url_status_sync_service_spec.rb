# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::UrlStatusSyncService do
  let(:client) {
    instance_double(Yandex::ApiClient, setup_problem: nil, data_status: "OK")
  }

  def list(path, samples)
    allow(client).to receive(:get).with(path, hash_including(:offset)) do |_, params|
      {
        "count" => samples.size,
        "samples" => samples.drop(params[:offset]).first(1)
      }
    end
  end

  def status(path)
    Yandex::UrlStatus.find_by(url: "https://blog.example.com/#{path}")
  end

  before do
    %w[found dropped back seen new].each do |path|
      SitemapPage.create!(
        url: "https://blog.example.com/#{path}",
        last_modified_at: Time.utc(2026, 12, 1)
      )
    end
    list("search-urls/in-search/samples", [
      {
        "url" => "https://blog.example.com/found/",
        "last_access" => "2026-12-20T00:00:00,000+0300",
        "title" => "Found"
      },
      {
        "url" => "https://blog.example.com/back",
        "last_access" => "2026-12-20T00:00:00,000+0300",
        "title" => "Back"
      }
    ])
    list("search-urls/events/samples", [
      {
        "url" => "https://blog.example.com/dropped",
        "event" => "REMOVED_FROM_SEARCH",
        "event_date" => "2026-12-18T00:00:00,000+0300",
        "excluded_url_status" => "LOW_QUALITY"
      },
      {
        "url" => "https://blog.example.com/dropped",
        "event" => "APPEARED_IN_SEARCH",
        "event_date" => "2026-12-10T00:00:00,000+0300"
      },
      {
        "url" => "https://blog.example.com/back",
        "event" => "REMOVED_FROM_SEARCH",
        "event_date" => "2026-12-10T00:00:00,000+0300",
        "excluded_url_status" => "OTHER"
      }
    ])
    list("indexing/samples", [
      {
        "url" => "https://blog.example.com/seen",
        "http_code" => 200,
        "access_date" => "2026-12-21T00:00:00,000+0300"
      }
    ])
  end

  it "reads each page's state off Yandex's lists, by its latest event" do
    expect(described_class.call(client: client).summary).to eq("5 created, 0 updated, 0 unchanged, 0 failed")

    expect(status("found")).to have_attributes(state: "in_search", title: "Found")
    expect(status("dropped")).to have_attributes(state: "excluded", excluded_reason: "LOW_QUALITY")
    expect(status("back")).to have_attributes(state: "in_search", excluded_reason: nil)
    expect(status("seen")).to have_attributes(state: "crawled", http_status: 200, last_crawled_at: Time.utc(2026, 12, 20, 21))
    expect(status("new")).to have_attributes(state: "unknown", last_crawled_at: nil)
  end

  it "waits without an error while the site is new" do
    allow(client).to receive(:data_status).and_return("NOT_LOADED")
    allow(client).to receive(:get).and_raise(Yandex::ApiClient::NotReady, "not ready")

    expect(described_class.call(client: client).summary).to eq("0 created, 0 updated, 0 unchanged, 0 failed")
  end

  it "counts pages that didn't change as unchanged" do
    described_class.call(client: client)

    expect(described_class.call(client: client).summary).to eq("0 created, 0 updated, 5 unchanged, 0 failed")
  end

  it "saves nothing when one of the lists is refused" do
    allow(client).to receive(:get).with("indexing/samples", anything).and_raise(Yandex::ApiClient::Error, "nope")

    expect(described_class.call(client: client).errors).to eq(["Yandex URL status: nope"])
    expect(Yandex::UrlStatus.count).to eq(0)
  end
end
