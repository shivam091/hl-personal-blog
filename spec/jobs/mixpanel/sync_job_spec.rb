# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::SyncJob do
  it "updates the request it was enqueued for" do
    allow(Mixpanel::SyncService).to receive(:call) {
      SyncResult.new(0, 0, 0, ["Mixpanel: quota exceeded"])
    }
    request = SyncRequest.enqueue("mixpanel", from_date: Date.new(2026, 10, 6), to_date: Date.new(2026, 10, 12))

    described_class.perform_now(7, "2026-10-12", request_id: request.id.to_s)

    expect(SyncRequest.count).to eq(1)
    expect(request.reload).to have_attributes(status: "failed", error_messages: ["Mixpanel: quota exceeded"])
  end
end
