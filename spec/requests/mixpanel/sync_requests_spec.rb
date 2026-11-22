# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel sync requests", type: :request do
  it "lists a Mixpanel sync with its days" do
    SyncRequest.create!(kind: "mixpanel", trigger: "rake", status: "succeeded", from_date: Date.new(2026, 10, 1), to_date: Date.new(2026, 10, 7))

    get sync_requests_path

    rows = Nokogiri::HTML5(response.body).css("tbody tr").map { it.text.squish }
    expect(rows.find { it.include?("Mixpanel events & sessions") }).to include("Mixpanel", "1 Oct, 2026 – 7 Oct, 2026 (7 days)")
  end
end
