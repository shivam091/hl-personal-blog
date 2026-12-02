# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::IndexingSyncService do
  let(:client) { instance_double(Seznam::ApiClient, setup_problem: nil) }
  let(:today) { Date.new(2026, 12, 28) }
  let(:history) do
    [
      {
        "date" => "2026-12-26",
        "counts" => {
          "error" => 2,
          "downloaded" => 40,
          "redirected" => 3,
          "indexed" => 30
        }
      },
      {
        "date" => "2026-12-27",
        "counts" => {
          "error" => 1,
          "doc_count" => 42,
          "redirected" => 3,
          "indexed" => 31
        }
      }
    ]
  end
  let(:documents) do
    {
      "content" => {"count" => 38, "urls" => []},
      "doc_count" => {"count" => 43, "urls" => []},
      "index" => {"count" => 32, "urls" => ["https://blog.example.com/a"]},
      "redirect" => {"count" => 1, "urls" => ["https://blog.example.com/old"]},
      "error" => {
        "count" => 2,
        "urls" => %w[https://blog.example.com/x https://blog.example.com/y]
      }
    }
  end

  def answer(documents, history)
    allow(client).to receive(:get).with("web/documents").and_return(documents)
    allow(client).to receive(:get).with("web/documents-history").and_return(history)
  end

  def sync(today = self.today)
    described_class.call(client: client, today: today)
  end

  def urls(kind)
    Seznam::SampleUrl.where(kind: kind).pluck(:url)
  end

  it "keeps each day's counts, with today's off the current ones, and the addresses" do
    answer(documents, history)

    expect(sync.summary).to eq("7 created, 0 updated, 0 unchanged, 0 failed")
    expect(Seznam::IndexDay.order(date: :asc).pluck(:indexed, :downloaded, :redirected, :failed)).to eq([[30, 40, 3, 2], [31, 42, 3, 1], [32, 43, 1, 2]])
    expect(urls("error")).to contain_exactly("https://blog.example.com/x", "https://blog.example.com/y")
    expect(sync.summary).to eq("0 created, 0 updated, 7 unchanged, 0 failed")
  end

  it "drops an address no longer listed and keeps when the rest were first seen" do
    answer(documents, history)
    sync
    documents["error"] = {
      "count" => 1,
      "urls" => ["https://blog.example.com/x"]
    }
    documents["redirect"] = {"count" => 0, "urls" => []}

    sync(today + 1)

    expect(Seznam::SampleUrl.where(kind: "error").pluck(:url, :first_seen_on)).to eq([["https://blog.example.com/x", today]])
    expect(urls("redirect")).to be_empty
  end

  it "keeps the addresses when Seznam counts some but names none" do
    answer(documents, history)
    sync
    documents["error"] = {"count" => 2, "urls" => []}

    sync

    expect(urls("error").size).to eq(2)
  end

  it "says when Seznam has no data yet" do
    answer(nil, nil)

    expect(sync.errors).to eq(["Seznam indexing: #{Seznam::ApiClient::NOT_READY}"])
  end

  it "reports a refusal" do
    allow(client).to receive(:get).and_raise(Seznam::ApiClient::Error, "nope")

    expect(sync).to have_attributes(errors: ["Seznam indexing: nope"], failed?: true)
  end
end
