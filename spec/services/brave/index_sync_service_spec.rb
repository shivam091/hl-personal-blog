# encoding: UTF-8

require "rails_helper"

RSpec.describe Brave::IndexSyncService do
  let(:client) { instance_double(Brave::ApiClient, setup_problem: nil) }
  let(:answers) { {} }

  before do
    allow(client).to receive(:search) { |query| answers.fetch(query, []) }
    %w[post/a post/b-c post/d].each { |path| page(path) }
  end

  def page(path, **attributes)
    SitemapPage.create!(url: url(path), last_modified_at: Time.utc(2026, 12, 1), **attributes)
  end

  def url(path) = "https://harshal-ladhe.in/#{path}"

  def found
    Brave::PageStatus.all.to_h { |status| [status.sitemap_page.url.delete_prefix("https://harshal-ladhe.in/"), status.found] }
  end

  def sync = described_class.call(client: client)

  it "settles every page a search turns up, so none is searched for twice" do
    page("post/gone", removed_from_sitemap_at: Time.utc(2026, 12, 2))
    answers["site:harshal-ladhe.in post a"] = [url("post/a/"), url("post/d"), "https://harshal-ladhe.in/elsewhere"]

    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")
    expect(found).to eq("post/a" => true, "post/b-c" => false, "post/d" => true)
    expect(client).to have_received(:search).with("site:harshal-ladhe.in post b c")
    expect(client).to have_received(:search).twice
  end

  it "corrects a page a later search finds, and counts it once" do
    answers["site:harshal-ladhe.in post d"] = [url("post/a"), url("post/d")]

    expect(sync.created).to eq(3)
    expect(found).to include("post/a" => true)
  end

  it "leaves pages checked in the last week alone, and says what changed after it" do
    sync
    expect(sync.summary).to eq("0 created, 0 updated, 0 unchanged, 0 failed")

    answers["site:harshal-ladhe.in post a"] = [url("post/a")]
    travel_to(8.days.from_now) { expect(sync.summary).to eq("0 created, 1 updated, 2 unchanged, 0 failed") }
  end

  it "stops when the month's searches are used up" do
    allow(Brave::Quota).to receive(:allowance).and_return(1)

    result = sync

    expect(result.created).to eq(1)
    expect(result.errors.sole).to include("leaving 2 pages unchecked")
  end

  it "stops at once when every search would be refused, keeping what it has" do
    calls = 0
    allow(client).to receive(:search) do
      (calls += 1) == 1 ? [] : raise(Brave::ApiClient::Error.new("No credit", code: "CREDIT_EXHAUSTED"))
    end

    expect(sync).to have_attributes(created: 1, errors: ["Brave index: No credit"])
    expect(calls).to eq(2)
  end

  it "leaves a page whose search failed unchecked, and gives up after three in a row" do
    page("post/e")
    allow(client).to receive(:search).and_raise(Brave::ApiClient::Error, "timeout")

    expect(sync.errors.last).to eq("Stopped after 3 failures in a row, with 1 page unchecked")
    expect(found).to be_empty
  end
end
