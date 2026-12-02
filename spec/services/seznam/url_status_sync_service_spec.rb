# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::UrlStatusSyncService do
  let(:client) { instance_double(Seznam::ApiClient, setup_problem: nil) }
  let(:crawled) { Time.utc(2026, 12, 20) }

  def page(path)
    SitemapPage.create!(
      url: "https://blog.example.com/#{path}",
      last_modified_at: Time.utc(2026, 12, 1)
    )
  end

  def answer(path, value)
    allow(client).to receive(:get).with("web/document", url: "https://blog.example.com/#{path}").and_return(value)
  end

  def state(path)
    Seznam::UrlStatus.find_by(url: "https://blog.example.com/#{path}").state
  end

  before {
    allow(client).to receive(:get).with("web/documents").and_return("index" => {"count" => 1})
  }

  it "tells each page's state from Seznam's flags" do
    %w[found failed moved seen new gone].each { |path| page(path) }
    answer("found", {
      "isIndexed" => true,
      "isError" => true,
      "title" => "Found",
      "meta" => {"desc" => "About it"},
      "downloadTimestamp" => crawled.to_i,
      "indexTimestamp" => crawled.to_i + 60
    })
    answer("failed", {"isError" => true})
    answer("moved", {"isRedirect" => true})
    answer("seen", {"isIndexed" => false, "downloadTimestamp" => crawled.to_i})
    answer("new", nil)
    allow(client).to receive(:get).with("web/document", url: "https://blog.example.com/gone").and_raise(Seznam::ApiClient::Error.new(
      "none",
      status: 404
    ))

    expect(described_class.call(client: client).summary).to eq("6 created, 0 updated, 0 unchanged, 0 failed")
    expect(%w[found failed moved seen new gone].map { |path| state(path) }).to eq(%w[indexed error redirect crawled unknown unknown])
    expect(Seznam::UrlStatus.find_by(state: "indexed"))
      .to have_attributes(title: "Found", description: "About it", last_crawled_at: crawled, indexed_at: crawled + 60)
    expect(described_class.call(client: client).unchanged).to eq(6)
  end

  it "keeps when a page was first found indexed, even after it drops out" do
    page("a")
    answer("a", {"isIndexed" => true, "indexTimestamp" => crawled.to_i})
    described_class.call(client: client)

    answer("a", {"isIndexed" => true, "indexTimestamp" => crawled.to_i + 3600})
    described_class.call(client: client)
    answer("a", {"isIndexed" => false, "indexTimestamp" => crawled.to_i + 7200})
    described_class.call(client: client)

    expect(Seznam::UrlStatus.find_by(url: "https://blog.example.com/a"))
      .to have_attributes(state: "unknown", indexed_at: crawled + 7200, first_indexed_at: crawled)
  end

  it "leaves the first indexed time empty while a page is only processed" do
    page("a")
    answer("a", {
      "isIndexed" => false,
      "downloadTimestamp" => crawled.to_i,
      "indexTimestamp" => crawled.to_i
    })

    described_class.call(client: client)

    expect(Seznam::UrlStatus.find_by(url: "https://blog.example.com/a"))
      .to have_attributes(state: "crawled", indexed_at: crawled, first_indexed_at: nil)
  end

  it "asks about no page while Seznam has no data" do
    page("a")
    allow(client).to receive(:get).with("web/documents").and_return(nil)

    expect(described_class.call(client: client).errors).to eq(["Seznam URL status: #{Seznam::ApiClient::NOT_READY}"])
    expect(Seznam::UrlStatus.count).to eq(0)
  end

  it "stops once several pages in a row fail" do
    %w[a b c d].each { |path| page(path) }
    allow(client).to receive(:get).with("web/document", anything).and_raise(Seznam::ApiClient::Error.new(
      "no",
      status: 401
    ))

    expect(described_class.call(client: client).errors.last).to eq("Stopped after 3 failures in a row, with 1 left unchecked")
  end

  it "settles a reindex request once the page is crawled after it" do
    page("a")
    page("b")
    answer("a", {"downloadTimestamp" => crawled.to_i})
    answer("b", {"downloadTimestamp" => crawled.to_i})
    before = Seznam::ReindexRequest.create!(
      url: "https://blog.example.com/a",
      state: "sent",
      requested_at: crawled - 1.hour
    )
    after = Seznam::ReindexRequest.create!(
      url: "https://blog.example.com/b",
      state: "sent",
      requested_at: crawled + 1.hour
    )

    described_class.call(client: client)

    expect([before, after].map { |request| request.reload.state }).to eq(%w[crawled sent])
  end
end
