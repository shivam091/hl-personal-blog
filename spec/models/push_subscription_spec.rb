# encoding: UTF-8

require "rails_helper"

RSpec.describe PushSubscription do
  let(:keys) { {public_key: "public", private_key: "private"} }
  let!(:phone) do
    described_class.create!(endpoint: "https://fcm.googleapis.com/fcm/send/abc", p256dh: "p", auth: "a",
      user_agent: "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36")
  end

  before do
    allow(Rails.application.credentials).to receive(:web_push) { keys }
    allow(SyncMailer).to receive(:notify_to).and_return("admin@example.com")
  end

  def http_response(code)
    Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "").tap do |response|
      response.instance_variable_set(:@read, true)
      response.instance_variable_set(:@body, "")
    end
  end

  describe ".notify" do
    it "sends each device the message, and records the call by its push service's origin only" do
      allow(WebPush).to receive(:payload_send).and_return(http_response(201))

      expect(described_class.notify(title: "Feed sync failed", body: "x" * 200, path: "/sync-requests", tag: "sync-feed")).to eq(1)

      expect(WebPush).to have_received(:payload_send).with(
        hash_including(endpoint: phone.endpoint, p256dh: "p", auth: "a", urgency: "high",
          vapid: {public_key: "public", private_key: "private", subject: "mailto:admin@example.com"})
      ) { |args| expect(JSON.parse(args[:message])).to include("title" => "Feed sync failed", "path" => "/sync-requests", "tag" => "sync-feed") }
      expect(phone.reload.last_sent_at).to be_present
      expect(ExternalCall.last).to have_attributes(service: "Web Push", url: "https://fcm.googleapis.com/", status: 201)
    end

    it "shortens a long body for a lock screen" do
      allow(WebPush).to receive(:payload_send).and_return(http_response(201))

      described_class.notify(title: "t", body: "x" * 200, path: "/")

      expect(WebPush).to have_received(:payload_send) { |args| expect(JSON.parse(args[:message])["body"].length).to eq(described_class::BODY_LENGTH) }
    end

    it "drops a device its push service says is gone" do
      allow(WebPush).to receive(:payload_send).and_raise(WebPush::ExpiredSubscription.new(http_response(410), "fcm.googleapis.com"))

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(described_class.count).to eq(0)
      expect(ExternalCall.last).to have_attributes(status: 410)
    end

    it "keeps a device the push service failed to reach, and doesn't raise" do
      allow(WebPush).to receive(:payload_send).and_raise(Errno::ECONNREFUSED)

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(described_class.count).to eq(1)
    end

    it "sends nothing without a key pair" do
      allow(Rails.application.credentials).to receive(:web_push).and_return(nil)
      allow(WebPush).to receive(:payload_send)

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(WebPush).not_to have_received(:payload_send)
    end
  end

  it "takes only an https endpoint, once" do
    expect(described_class.new(endpoint: "http://push.example/x", p256dh: "p", auth: "a")).not_to be_valid
    expect(described_class.new(endpoint: phone.endpoint, p256dh: "p", auth: "a")).not_to be_valid
  end

  it "names a device by its browser and system" do
    expect(phone.device).to eq("Chrome on Android")
    expect(described_class.new(user_agent: "Mozilla/5.0 (Windows NT 10.0) Chrome/131.0 Safari/537.36 Edg/131.0").device).to eq("Edge on Windows")
    expect(described_class.new.device).to eq("Unknown device")
  end
end
