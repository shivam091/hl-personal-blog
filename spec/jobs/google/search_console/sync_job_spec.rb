# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::SyncJob do
  it "syncs performance over the given days, then sitemaps and URL inspections" do
    [Google::SearchConsole::SyncService, Google::SearchConsole::SitemapSyncService, Google::SearchConsole::UrlInspectionSyncService].each do |service|
      allow(service).to receive(:call) { SyncResult.new(2, 1, 0, []) }
    end

    travel_to(Time.zone.local(2026, 10, 12, 12)) do
      described_class.perform_now(30)
    end

    expect(Google::SearchConsole::SyncService).to have_received(:call).with(days: 30, today: Date.new(2026, 10, 12))
    expect(Google::SearchConsole::SitemapSyncService).to have_received(:call)
    expect(Google::SearchConsole::UrlInspectionSyncService).to have_received(:call)
  end

  it "inspects only new entries when given no limit, as the run it repeats did" do
    service = instance_double(Google::SearchConsole::UrlInspectionSyncService, inspect_new_entries: SyncResult.empty)
    allow(Google::SearchConsole::UrlInspectionSyncService).to receive(:new) {
      service
    }

    described_class.perform_now(only: ["url_inspections"], limit: nil)

    expect(service).to have_received(:inspect_new_entries)
  end

  it "syncs a past range, and only the parts asked for" do
    [Google::SearchConsole::SyncService, Google::SearchConsole::SitemapSyncService, Google::SearchConsole::UrlInspectionSyncService].each do |service|
      allow(service).to receive(:call) { SyncResult.empty }
    end

    described_class.perform_now(10, "2026-09-30", only: ["performance"])

    expect(Google::SearchConsole::SyncService).to have_received(:call).with(days: 10, today: Date.new(2026, 9, 30))
    expect(Google::SearchConsole::SitemapSyncService).not_to have_received(:call)
    expect(Google::SearchConsole::UrlInspectionSyncService).not_to have_received(:call)
  end

  it "records each part of a Search Console run as its own request" do
    [
      Google::SearchConsole::SyncService, Google::SearchConsole::SitemapSyncService, Google::SearchConsole::UrlInspectionSyncService
    ].each do |service|
      allow(service).to receive(:call) { SyncResult.new(1, 0, 0, []) }
    end

    travel_to(Time.zone.local(2026, 10, 12, 12)) do
      described_class.perform_now(7)
    end

    expect(SyncRequest.pluck(:kind)).to contain_exactly("search_console_performance", "search_console_sitemaps", "url_inspections")
    expect(SyncRequest.find_by(kind: "search_console_performance"))
      .to have_attributes(trigger: "job", status: "succeeded", from_date: Date.new(2026, 10, 6), to_date: Date.new(2026, 10, 12))
    expect(SyncRequest.find_by(kind: "url_inspections").limit).to eq(100)
  end

  it "updates the request a job was enqueued for" do
    allow(Google::SearchConsole::SyncService).to receive(:call) {
      SyncResult.new(0, 0, 0, ["Search Console: quota exceeded"])
    }
    request = SyncRequest.enqueue("search_console_performance", from_date: Date.new(2026, 10, 6), to_date: Date.new(2026, 10, 12))

    described_class.perform_now(7, "2026-10-12", only: ["performance"], request_id: request.id.to_s)

    expect(SyncRequest.count).to eq(1)
    expect(request.reload).to have_attributes(status: "failed", error_messages: ["Search Console: quota exceeded"])
  end
end
