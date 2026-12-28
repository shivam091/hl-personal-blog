# encoding: UTF-8

require "rails_helper"

RSpec.describe Brave::Quota do
  it "counts searches against the free ones, starting again each month in UTC" do
    travel_to(Time.utc(2026, 12, 31, 23)) do
      2.times { described_class.count_search("X-RateLimit-Limit" => "50, 0", "X-RateLimit-Remaining" => "49, 0") }
      expect(described_class.current).to have_attributes(searches: 2, left: 998, plan_limit: nil, renews_at: Time.utc(2027, 1, 1))
    end
    travel_to(Time.utc(2027, 1, 1, 1)) { expect(described_class.current.left).to eq(1_000) }
  end

  it "goes by the plan's own monthly limit when that leaves less" do
    described_class.count_search("X-RateLimit-Limit" => "1, 2000", "X-RateLimit-Remaining" => "0, 7")

    expect(described_class.current).to have_attributes(plan_limit: 2000, left: 7)
  end

  it "keeps what a check found, and clears it once Brave answers" do
    client = instance_double(Brave::ApiClient, setup_problem: nil)
    allow(client).to receive(:search).and_raise(Brave::ApiClient::Error, "No credit")
    expect(described_class.check(client: client)).to have_attributes(problem: "No credit", checked_at: be_present)

    allow(client).to receive(:search).and_return([])
    expect(described_class.check(client: client).problem).to be_nil
    expect(client).to have_received(:search).with("site:harshal-ladhe.in", count: 1).twice
  end
end
