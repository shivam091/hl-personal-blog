# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::ReindexSubmitService do
  let(:client) {
    instance_double(Seznam::ApiClient, setup_problem: nil, post: nil)
  }
  let(:urls) { %w[a b c d].map { |path| "https://blog.example.com/#{path}" } }

  def submit(urls = nil)
    described_class.call(urls: urls, client: client)
  end

  def refusal(status)
    Seznam::ApiClient::Error.new("refused", status: status)
  end

  it "sends what the day's limit allows, counting the last 24 hours" do
    stub_const("#{described_class}::DAILY_LIMIT", 3)
    Seznam::ReindexRequest.create!(
      url: urls[3],
      state: "sent",
      requested_at: 1.hour.ago
    )
    Seznam::ReindexRequest.create!(
      url: urls[3],
      state: "sent",
      requested_at: 25.hours.ago
    )

    result = submit(urls.first(3))

    expect(result).to have_attributes(created: 2, errors: ["Seznam's daily limit allows 2 more, so 1 of 3 weren't sent. Send them tomorrow."])
    expect(client).to have_received(:post).with("web/document/reindex", url: urls[0])
    expect(submit(urls.first(1)).errors.first).to start_with("Seznam's daily reindex limit is used up")
    expect(client).to have_received(:post).twice
  end

  it "keeps a refusal with its page and stops after several in a row" do
    allow(client).to receive(:post).and_raise(refusal(403))

    expect(submit(urls).errors.last).to eq("Stopped after 3 failures in a row, with 1 left unsent")
    expect(Seznam::ReindexRequest.pluck(:state, :error).uniq).to eq([%w[refused refused]])
  end

  it "stops when Seznam says the limit is reached" do
    allow(client).to receive(:post).and_raise(refusal(429))

    expect(submit(urls).errors).to eq(["Seznam's reindex limit was reached, so 4 of 4 weren't sent. Send them later."])
    expect(Seznam::ReindexRequest.count).to eq(0)
  end

  it "sends only the pages changed since they were crawled or asked for when given none" do
    changed = Time.utc(2026, 12, 10)
    pages = urls.map do |url|
      SitemapPage.create!(url: url, last_modified_at: changed)
    end
    Seznam::UrlStatus.create!(
      sitemap_page: pages[0],
      url: urls[0],
      state: "indexed",
      last_crawled_at: changed + 1.day
    )
    Seznam::UrlStatus.create!(
      sitemap_page: pages[1],
      url: urls[1],
      state: "indexed",
      last_crawled_at: changed - 1.day
    )
    Seznam::ReindexRequest.create!(
      url: urls[2],
      state: "sent",
      requested_at: changed + 1.day
    )
    Seznam::ReindexRequest.create!(
      url: urls[3],
      state: "refused",
      requested_at: changed + 1.day
    )

    submit

    expect(client).to have_received(:post).twice
    expect(client).to have_received(:post).with("web/document/reindex", url: urls[1])
    expect(client).to have_received(:post).with("web/document/reindex", url: urls[3])
  end
end
