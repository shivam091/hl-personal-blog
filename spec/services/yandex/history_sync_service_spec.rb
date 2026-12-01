# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::HistorySyncService do
  let(:client) { instance_double(Yandex::ApiClient, setup_problem: nil) }
  let(:limits) {
    [
      {"feature" => "PRO_SERP", "remaining" => 100, "tariff_id" => nil},
      {"feature" => "PRO_SERP", "remaining" => 500_000, "tariff_id" => "paid"}
    ]
  }
  let(:file) do
    ActiveSupport::Gzip.compress(<<~CSV)
      "date","host","path","query","regionId","regionName","clicks","impressions","position"
      "2026-12-06","https://blog.example.com","/a","css grid","994","Индия","1","3","4"
      "2026-12-06","https://blog.example.com","/a","css grid","225","Россия","0","1","8"
      "2026-12-12","https://blog.example.com","/a","css grid","225","Россия","0","6","1"
    CSV
  end

  before do
    allow(Blog).to receive_messages(url: "https://blog.example.com", host: "blog.example.com")
    allow(client).to receive(:get).with("pro/limits") { {"limits" => limits} }
    allow(client).to receive(:get).with("pro/serp/dates")
      .and_return("dates" => ((Date.new(2026, 12, 1)..Date.new(2026, 12, 27)).to_a - [Date.new(2026, 12, 7)]).map(&:iso8601))
    allow(client).to receive(:post).and_return("task_id" => "t-1")
    allow(client).to receive(:get).with("pro/serp/queries/download/t-1").and_return("download_status" => "IN_PROGRESS")
    stat("/a", Date.new(2026, 12, 12))
  end

  def stat(path, date)
    Yandex::Stat.create!(
      report: "page",
      date: date,
      page: "https://blog.example.com#{path}",
      page_path: path,
      impressions: 5
    )
  end

  def sync
    described_class.call(client: client, today: Date.new(2026, 12, 29))
  end

  it "asks once for the days before the first sync, leaving out one Yandex doesn't offer, on free requests alone" do
    2.times { sync }

    expect(client).to have_received(:post).once.with(
      "pro/serp/queries/download/",
      dates: %w[2026-12-11 2026-12-10 2026-12-09 2026-12-08 2026-12-06 2026-12-05],
      paths: ["/a"],
      region_ids: [],
      use_pro_tariff: "false"
    )
  end

  it "asks for no more than the free requests left" do
    limits.first["remaining"] = 2
    sync

    expect(Yandex::HistoryExport.all.sole.days).to eq(%w[2026-12-11 2026-12-10])
  end

  it "adds a ready export's rows up by page and query, leaving days already synced as they were" do
    sync
    allow(client).to receive(:get).with("pro/serp/queries/download/t-1").and_return("download_status" => "SUCCESS", "url" => "https://storage.example/t-1")
    allow(client).to receive(:download).with("https://storage.example/t-1").and_return(file)

    expect(sync.summary).to eq("3 created, 0 updated, 0 unchanged, 0 failed")

    expect(Yandex::Stat.pages.find_by(date: Date.new(2026, 12, 6))).to have_attributes(clicks: 1, impressions: 4, position: 5.0, exported: true)
    expect(Yandex::Stat.pages.find_by(date: Date.new(2026, 12, 12)).impressions).to eq(5)
    expect(Yandex::Stat.queries.find_by(date: Date.new(2026, 12, 6))).to have_attributes(query: "css grid", impressions: 4)
    expect(Yandex::HistoryExport.all.sole).to have_attributes(state_label: "Collected", row_count: 3)
  end

  it "takes an empty file as an export with nothing in it, not a failed one" do
    sync
    allow(client).to receive(:get).with("pro/serp/queries/download/t-1").and_return("download_status" => "SUCCESS", "url" => "https://storage.example/t-1")
    allow(client).to receive(:download).and_return(ActiveSupport::Gzip.compress(""))

    expect(sync.errors).to be_empty
    expect(Yandex::HistoryExport.all.sole).to have_attributes(state_label: "Collected", row_count: 0)
    expect(client).to have_received(:post).once
  end

  it "says why an export failed, and asks for its days again" do
    sync
    allow(client).to receive(:get).with("pro/serp/queries/download/t-1").and_return("download_status" => "FAILED", "error_message" => "expired")
    allow(client).to receive(:post).and_return("task_id" => "t-2")

    expect(sync.errors).to eq(["Yandex older data: expired"])
    expect(Yandex::HistoryExport.pending.sole.task_id).to eq("t-2")
  end
end
