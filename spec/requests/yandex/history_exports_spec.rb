# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex older data", type: :request do
  let(:service) { instance_double(Yandex::HistoryRequestService, ask: 2) }

  before do
    allow(Blog).to receive_messages(url: "https://blog.example.com", host: "blog.example.com")
    allow(Yandex::HistoryRequestService).to receive_messages(new: service, quota: Yandex::HistoryRequestService::Quota.new(left: 91))
  end

  around { |example|
    travel_to(Time.zone.parse("2026-12-29 12:00")) { example.run }
  }

  it "lists what was asked for and what's left of the day's free requests" do
    Yandex::HistoryExport.create!(
      task_id: "t",
      paths: ["/a"],
      days: %w[2026-12-06 2026-12-05],
      state: "SUCCESS",
      row_count: 4,
      requested_at: 1.day.ago
    )

    get yandex_history_exports_path

    row = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=history-exports] tbody tr").text.squish
    expect(row).to include("5 Dec, 2026 – 6 Dec, 2026", "/a", "Collected", "4")
    expect(response.body).to include("91")
  end

  it "asks for the days and pages picked" do
    post yandex_history_exports_path, params: {
      yandex_history_range: {
        from: "2026-12-05",
        to: "2026-12-06",
        pages: "https://blog.example.com/a"
      }
    }

    expect(service).to have_received(:ask).with(["/a"], [Date.new(2026, 12, 5), Date.new(2026, 12, 6)])
    expect(flash[:notice]).to include("using 2 requests")
  end

  it "refuses days the usual sync covers, and more than a day's free requests" do
    post yandex_history_exports_path, params: {
      yandex_history_range: {from: "2026-08-01", to: "2026-12-28", pages: "/a"}
    }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("newer days come with the usual sync", "more than the 100 a day Yandex gives for free")
    expect(service).not_to have_received(:ask)
  end
end
