# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex sitemaps", type: :request do
  let(:url) { "https://blog.example.com/sitemap.xml" }

  before { allow(Blog).to receive(:url).and_return("https://blog.example.com") }

  it "says when pages changed since Yandex last read the sitemap" do
    Yandex::Sitemap.create!(
      url: url,
      last_crawled_at: 2.days.ago,
      url_count: 513,
      recrawls_left: 7
    )
    SitemapPage.create!(
      url: "https://blog.example.com/a",
      last_modified_at: 1.day.ago
    )
    SitemapPage.create!(
      url: "https://blog.example.com/b",
      last_modified_at: 3.days.ago
    )

    get yandex_sitemaps_path

    expect(response.body).to include(url, "513", "1 page changed or left the sitemap since Yandex last read it.", "7 priority re-crawls left this month.")
  end

  it "says when Yandex hasn't read it yet" do
    Yandex::Sitemap.create!(url: url)

    get yandex_sitemaps_path(status: "waiting")

    expect(response.body).to include(url, "Not read yet")
  end

  it "queues a sync and a submission" do
    post sync_yandex_sitemaps_path
    post submit_yandex_sitemaps_path

    expect(Yandex::SyncJob).to have_been_enqueued.with(only: ["sitemaps"], request_id: SyncRequest.latest("yandex_sitemaps").id.to_s)
    expect(Yandex::SitemapSubmitJob).to have_been_enqueued.with(request_id: SyncRequest.latest("yandex_sitemap_submission").id.to_s)
  end
end
