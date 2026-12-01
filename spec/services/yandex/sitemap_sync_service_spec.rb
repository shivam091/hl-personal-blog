# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::SitemapSyncService do
  let(:url) { "https://blog.example.com/sitemap.xml" }
  let(:newer) { instance_double(Yandex::ApiClient) }
  let(:client) {
    instance_double(Yandex::ApiClient, setup_problem: nil, newer: newer)
  }
  let(:added) {
    [
      {
        "sitemap_id" => "a1",
        "sitemap_url" => url,
        "added_date" => "2026-12-26T06:03:58.008+03:00"
      }
    ]
  }
  let(:read) { [] }

  before do
    allow(client).to receive(:get).with("user-added-sitemaps", anything) {
      {"sitemaps" => added}
    }
    allow(client).to receive(:get).with("sitemaps", anything) {
      {"sitemaps" => read}
    }
    allow(newer).to receive(:get).with("sitemaps/recrawl")
      .and_return("host_sitemaps_recrawl_limit_info" => {
        "monthly_limit_requests" => 10,
        "requests_count" => 3,
        "nearest_allowed_day" => "2026-12-27T00:00:00.000+03:00"
      })
  end

  it "lists a sitemap before Yandex has read it, then with what it read" do
    described_class.call(client: client)
    expect(Yandex::Sitemap.all.sole).to have_attributes(sources: ["WEBMASTER"], last_crawled_at: nil, recrawls_left: 7)

    read << {
      "sitemap_id" => "a1",
      "sitemap_url" => url,
      "last_access_date" => "2026-12-27T00:00:00,000+0300",
      "urls_count" => 513,
      "errors_count" => 0,
      "sources" => ["ROBOTS_TXT"]
    }
    described_class.call(client: client)
    expect(Yandex::Sitemap.all.sole).to have_attributes(sources: %w[ROBOTS_TXT WEBMASTER], url_count: 513, last_crawled_at: Time.utc(2026, 12, 26, 21))
  end
end
