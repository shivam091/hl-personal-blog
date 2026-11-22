# encoding: UTF-8

require "rails_helper"

RSpec.describe SyncRequest, "for Mixpanel's syncs" do
  it "updates the request a Mixpanel job was enqueued for" do
    allow(Mixpanel::SyncService).to receive(:call) { SyncResult.new(0, 0, 0, ["Mixpanel: quota exceeded"]) }
    request = described_class.enqueue("mixpanel", from_date: Date.new(2026, 10, 6), to_date: Date.new(2026, 10, 12))

    Mixpanel::SyncJob.perform_now(7, "2026-10-12", request_id: request.id.to_s)

    expect(described_class.count).to eq(1)
    expect(request.reload).to have_attributes(status: "failed", error_messages: ["Mixpanel: quota exceeded"])
  end
end
