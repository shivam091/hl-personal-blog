# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::RecrawlSyncService do
  let(:client) { instance_double(Yandex::ApiClient, setup_problem: nil) }
  let(:urls) { %w[a b c].map { |path| "https://blog.example.com/#{path}" } }

  it "settles what was asked here and adds what was asked on Webmaster" do
    Yandex::RecrawlRequest.create!(
      task_id: "one",
      url: urls[0],
      state: "IN_PROGRESS",
      requested_at: Time.utc(2026, 12, 1)
    )
    tasks = [
      {
        "task_id" => "one",
        "url" => urls[0],
        "added_time" => "2026-12-01T03:00:00,000+0300",
        "state" => "DONE"
      },
      {
        "task_id" => "two",
        "url" => urls[1],
        "added_time" => "2026-12-02T03:00:00,000+0300",
        "state" => "FAILED"
      }
    ]
    allow(client).to receive(:get).with("recrawl/queue", hash_including(offset: 0)).and_return("tasks" => tasks)
    allow(client).to receive(:get).with("recrawl/queue", hash_including(offset: 2)).and_return("tasks" => [])

    result = described_class.call(client: client)

    expect(result).to have_attributes(created: 1, updated: 1, errors: [])
    expect(Yandex::RecrawlRequest.order(task_id: :asc).pluck(:state)).to eq(%w[DONE FAILED])
    expect(Yandex::RecrawlRequest.find_by(task_id: "two").requested_at).to eq(Time.utc(2026, 12, 2))
  end
end
