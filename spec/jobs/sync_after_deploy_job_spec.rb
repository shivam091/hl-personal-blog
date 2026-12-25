# encoding: UTF-8

require "rails_helper"

RSpec.describe SyncAfterDeployJob, type: :job do
  let(:ids) { {"sitemap" => "1", "feed" => "2"} }

  it "syncs the sitemap before the feed" do
    expect(SyncSitemapJob).to receive(:perform_now).with(request_id: "1").ordered
    expect(SyncFeedJob).to receive(:perform_now).with(request_id: "2").ordered

    described_class.perform_now(ids)
  end

  it "still syncs the feed when the sitemap sync fails" do
    allow(SyncSitemapJob).to receive(:perform_now).and_raise("down")
    expect(SyncFeedJob).to receive(:perform_now).with(request_id: "2")

    expect { described_class.perform_now(ids) }.to raise_error("down")
  end
end
