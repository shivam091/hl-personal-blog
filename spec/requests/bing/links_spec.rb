# encoding: UTF-8

require "rails_helper"

RSpec.describe "Bing inbound links", type: :request do
  let(:page) { Nokogiri::HTML5(response.body) }

  it "shows the latest day's links, with each day's totals" do
    Bing::LinkCount.create!(date: Date.new(2026, 12, 20), url: "https://example.com/a", count: 1)
    Bing::LinkCount.create!(date: Date.new(2026, 12, 21), url: "https://example.com/a", count: 2)
    Bing::LinkCount.create!(date: Date.new(2026, 12, 21), url: "https://example.com/b", count: 1)
    Bing::InboundLink.create!(date: Date.new(2026, 12, 21), target_url: "https://example.com/a", source_url: "https://other.example/x", anchor_text: "SVG tips")

    get bing_links_path

    tiles = page.css("section[aria-label^='Inbound links'] dl > div").map { |tile| tile.at_css("dd").text.squish }
    expect(tiles).to eq(%w[2 3 1])
    days = page.css("section[aria-labelledby=link-days] tbody tr").map { |row| row.css("td").map { |cell| cell.text.squish }.drop(1) }
    expect(days).to eq([%w[2 3], %w[1 1]])
    expect(page.at_css("section[aria-labelledby=linking-pages] tbody").text).to include("https://other.example/x", "SVG tips")
  end

  it "says when nothing has been synced yet" do
    get bing_links_path

    expect(response.body).to include("No inbound links synced yet")
  end

  it "tells a sync that found no links from no sync at all" do
    SyncRequest.create!(kind: "bing_links", status: "succeeded", finished_at: Time.current)

    get bing_links_path

    expect(response.body).to include("Bing knows of no links to the blog yet")
  end

  it "queues a sync" do
    expect { post sync_bing_links_path }.to change(SyncRequest, :count).by(1)
    expect(Bing::SyncJob).to have_been_enqueued.with(only: ["links"], request_id: SyncRequest.find_by(kind: "bing_links").id.to_s)
    expect(response).to redirect_to(bing_links_path)
  end
end
