# encoding: UTF-8

require "rails_helper"

RSpec.describe "Deploy webhook", type: :request, signed_out: true do
  include ActiveJob::TestHelper

  let(:secret) { "s3cret" }

  before do
    allow(Rails.application.credentials).to receive(:dig).and_call_original
    allow(Rails.application.credentials).to receive(:dig).with(:blog, :deploy_webhook_token) { secret }
  end

  def post_deploy(token = "s3cret")
    post webhooks_deploy_path, headers: token ? {"Authorization" => "Bearer #{token}"} : {}
  end

  it "queues the sitemap and feed syncs, without a session or CSRF token" do
    ActionController::Base.allow_forgery_protection = true

    expect { post_deploy }.to have_enqueued_job(SyncAfterDeployJob)
    expect(response).to have_http_status(:accepted)
    expect(SyncRequest.pluck(:kind, :trigger, :status)).to contain_exactly(%w[sitemap deploy queued], %w[feed deploy queued])
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "queues them once when the deploy asks again, but again for a later deploy" do
    2.times { post_deploy }
    expect(SyncRequest.count).to eq(2)

    travel(1.minute) { post_deploy }
    expect(SyncRequest.count).to eq(4)
  end

  it "refuses a wrong or missing secret" do
    [nil, "wrong"].each do |token|
      post_deploy(token)
      expect(response).to have_http_status(:unauthorized)
    end
    expect(SyncRequest.count).to eq(0)
  end

  context "when no secret is configured" do
    let(:secret) { nil }

    it "refuses everything" do
      post_deploy("")

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
