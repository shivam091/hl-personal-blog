# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::RecrawlHistory do
  subject(:history) { described_class.new(Yandex::RecrawlRequest.all) }

  def request(state, requested_at)
    Yandex::RecrawlRequest.create!(
      task_id: SecureRandom.uuid,
      url: "https://blog.example.com/post",
      state: state,
      requested_at: requested_at
    )
  end

  it "counts each day's requests by state, days without any included" do
    request("DONE", Time.zone.local(2026, 12, 1, 0, 30))
    request("BRAND_NEW", Time.zone.local(2026, 12, 1, 9))
    2.times { request("IN_PROGRESS", Time.zone.local(2026, 12, 3, 9)) }
    request("DONE", nil)

    expect(history.per).to eq(:day)
    expect(history.dates).to eq([Date.new(2026, 12, 1), Date.new(2026, 12, 2), Date.new(2026, 12, 3)])
    expect(history.states).to eq(%w[IN_PROGRESS DONE BRAND_NEW])
    expect(history.counts("DONE")).to eq([1, 0, 0])
    expect(history.counts("IN_PROGRESS")).to eq([0, 0, 2])
  end

  it "goes by week once there are too many days to tell apart" do
    request("DONE", Time.zone.local(2026, 11, 3, 9))
    request("DONE", Time.zone.local(2026, 12, 15, 9))

    expect(history.per).to eq(:week)
    expect(history.dates.first).to eq(Date.new(2026, 11, 2))
    expect(history.counts("DONE").sum).to eq(2)
  end

  it "has nothing without requests" do
    expect(history).not_to be_any
  end
end
