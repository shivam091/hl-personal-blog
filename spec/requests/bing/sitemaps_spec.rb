# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing sitemaps", type: :request do
  let!(:read) do
    Bing::Feed.create!(
      url: "https://example.com/sitemap.xml",
      feed_type: "Sitemap",
      status: "Success",
      url_count: 42,
      last_crawled_at: Time.utc(2026, 10, 10)
    )
  end
  let!(:pending) { Bing::Feed.create!(
    url: "https://example.com/atom.xml",
    feed_type: "Atom",
    status: "Pending"
  ) }

  it "lists sitemaps, filterable by status" do
    get bing_sitemaps_path

    expect(response.body).to include(read.url, pending.url)

    get bing_sitemaps_path(status: "other")
    expect(response.body).to include(pending.url)
    expect(response.body).not_to include(read.url)
  end

  it "exports the filtered sitemaps" do
    get bing_sitemaps_path(format: :csv, q: "sitemap")

    expect(CSV.parse(response.body)).to eq([
      ["URL", "Type", "Status", "Submitted", "Last crawled", "URLs", "Size (bytes)", "Compressed"],
      ["https://example.com/sitemap.xml", "Sitemap", "Success", nil, "2026-10-10T00:00:00Z", "42", "0", "No"]
    ])
  end

  it "queues a sync of just sitemaps" do
    expect { post sync_bing_sitemaps_path }.to change(SyncRequest, :count).by(1)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["sitemaps"], request_id: SyncRequest.find_by(kind: "bing_sitemaps").id.to_s)
    expect(response).to redirect_to(bing_sitemaps_path)
  end

  it "queues a sitemap submission" do
    expect { post submit_bing_sitemaps_path }.to have_enqueued_job(Bing::FeedSubmitJob)
    expect(SyncRequest.last.kind).to eq("bing_sitemap_submission")
    expect(response).to redirect_to(bing_sitemaps_path)
  end
end
