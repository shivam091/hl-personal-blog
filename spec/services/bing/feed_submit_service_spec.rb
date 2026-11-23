# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::FeedSubmitService do
  let(:client) { instance_double(Bing::ApiClient, configured?: true) }
  let(:refresh) { class_double(Bing::FeedSyncService, call: SyncResult.empty) }

  def submit
    described_class.call(site: "https://blog.example.com/", sitemap: "https://blog.example.com/sitemap.xml", client: client, refresh: refresh)
  end

  it "submits the blog's sitemap, then refreshes the list" do
    allow(client).to receive(:post)

    expect(submit.summary).to eq("0 created, 1 updated, 0 unchanged, 0 failed")
    expect(client).to have_received(:post).with("SubmitFeed", siteUrl: "https://blog.example.com/", feedUrl: "https://blog.example.com/sitemap.xml")
    expect(refresh).to have_received(:call)
  end

  it "reports Bing's refusal without refreshing" do
    allow(client).to receive(:post).and_raise(Bing::ApiClient::Error, "NotAuthorized (HTTP 400)")

    expect(submit.errors).to eq(["Bing sitemap submission: NotAuthorized (HTTP 400)"])
    expect(refresh).not_to have_received(:call)
  end
end
