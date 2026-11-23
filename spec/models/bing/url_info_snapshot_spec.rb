# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::UrlInfoSnapshot do
  around { |example| travel_to(Time.zone.parse("2026-12-19 12:00")) { example.run } }

  def page(path)
    CrawledPage.create!(url: "https://blog.example.com#{path}", last_modified_at: Time.utc(2026, 12, 1))
  end

  def info(page, **fields)
    Bing::UrlInfo.create!(crawled_page: page, url: page.url, fetched_at: Time.current, **fields)
  end

  it "keeps each saved answer for the day it was checked, the last of the day replacing the first" do
    post = page("/post")
    current = info(post)
    current.update!(http_status: 200, last_crawled_at: Time.utc(2026, 12, 18), fetched_at: 1.hour.from_now)
    travel 1.day
    current.update!(fetched_at: Time.current, http_status: 404)

    snapshots = described_class.history(post.id).to_a
    expect(snapshots.map { |snapshot| [snapshot.date, snapshot.state, snapshot.http_status] })
      .to eq([[Date.new(2026, 12, 19), "crawled", 200], [Date.new(2026, 12, 20), "failed", 404]])
    expect(snapshots.first).to have_attributes(url: post.url, last_crawled_at: Time.utc(2026, 12, 18))
  end

  it "clears a figure the next answer of the day no longer has" do
    post = page("/post")
    current = info(post, error: "UnknownError (HTTP 400)")
    current.update!(error: nil, http_status: 200)

    expect(described_class.history(post.id).sole).to have_attributes(state: "crawled", error: nil)
  end

  # Through the model rather than the sync, as the sync writes a refusal
  # with a plain save, however it paces and retries its lookups.
  it "keeps a refusal, with what Bing knew before" do
    post = page("/post")
    current = info(post, last_crawled_at: Time.utc(2026, 12, 10), fetched_at: 2.days.ago)
    current.assign_attributes(fetched_at: Time.current, error: "InvalidApiKey (HTTP 400)")
    current.save

    expect(described_class.history(post.id).map { |snapshot| [snapshot.state, snapshot.error] })
      .to eq([["crawled", nil], ["crawled", "InvalidApiKey (HTTP 400)"]])

    unseen = page("/unseen")
    Bing::UrlInfo.new(crawled_page: unseen, url: unseen.url, fetched_at: Time.current, error: "InvalidApiKey (HTTP 400)").save
    expect(described_class.history(unseen.id).sole.state).to eq("refused")
  end

  it "seeds the history from the current answers, once however often it runs" do
    post = page("/post")
    current = info(post, http_status: 200, fetched_at: 3.days.ago)
    described_class.delete_all

    expect(described_class.seed).to eq(1)
    expect(described_class.seed).to eq(1)
    expect(described_class.history(post.id).map(&:date)).to eq([current.fetched_at.to_date])
  end

  it "counts each page as its latest check by each day found it" do
    first = page("/first")
    second = page("/second")
    described_class.create!(crawled_page: first, url: first.url, date: Date.new(2026, 12, 16), state: "not_crawled")
    described_class.create!(crawled_page: second, url: second.url, date: Date.new(2026, 12, 17), state: "crawled")
    described_class.create!(crawled_page: first, url: first.url, date: Date.new(2026, 12, 18), state: "crawled")

    daily = described_class.daily_states

    expect(daily[:dates]).to eq((Date.new(2026, 12, 16)..Date.new(2026, 12, 19)).to_a)
    expect(daily[:states]["crawled"]).to eq([0, 1, 2, 2])
    expect(daily[:states]["not_crawled"]).to eq([1, 1, 0, 0])
  end

  it "has no days before the first check" do
    expect(described_class.daily_states).to eq(dates: [], states: {})
  end

  it "goes with its page" do
    post = page("/post")
    info(post)

    expect { post.destroy }.to change(described_class, :count).from(1).to(0)
  end

  it "exports a page's days" do
    post = page("/post")
    info(post, http_status: 301)

    rows = CSV.parse(described_class.to_csv(described_class.history(post.id)))
    expect(rows.first.first(4)).to eq(["Date", "URL", "State", "HTTP status"])
    expect(rows.second.first(4)).to eq(["2026-12-19", post.url, "Redirected", "301"])
  end
end
