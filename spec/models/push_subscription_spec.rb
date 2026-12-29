# encoding: UTF-8

require "rails_helper"

RSpec.describe PushSubscription do
  let(:keys) { {public_key: "public", private_key: "private"} }
  let!(:phone) do
    described_class.create!(
      endpoint: "https://fcm.googleapis.com/fcm/send/abc",
      p256dh: "p",
      auth: "a",
      user_agent: "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36"
    )
  end

  before do
    allow(Rails.application.credentials).to receive(:web_push) { keys }
    allow(SyncMailer).to receive(:notify_to) { "admin@example.com" }
  end

  def http_response(code)
    Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new(
      "1.1",
      code.to_s,
      ""
    ).tap do |response|
      response.instance_variable_set(:@read, true)
      response.instance_variable_set(:@body, "")
    end
  end

  describe ".notify" do
    it "sends each device the message, and records the call by its push service's origin only" do
      allow(WebPush).to receive(:payload_send) { http_response(201) }

      expect(described_class.notify(
        title: "Feed sync failed",
        body: "x" * 200,
        path: "/sync-requests",
        tag: "sync-feed"
      )).to eq(1)

      expect(WebPush).to have_received(:payload_send).with(hash_including(
        endpoint: phone.endpoint,
        p256dh: "p",
        auth: "a",
        urgency: "high",
        vapid: {
          public_key: "public",
          private_key: "private",
          subject: "mailto:admin@example.com"
        }
      )) { |args|
        expect(JSON.parse(args[:message])).to include(
          "title" => "Feed sync failed",
          "path" => "/sync-requests",
          "tag" => "sync-feed"
        )
      }
      expect(phone.reload.last_sent_at).to be_present
      expect(ExternalCall.last).to have_attributes(
        service: "Web Push",
        url: "https://fcm.googleapis.com/",
        status: 201
      )
    end

    it "shortens a long body for a lock screen" do
      allow(WebPush).to receive(:payload_send) { http_response(201) }

      described_class.notify(title: "t", body: "x" * 200, path: "/")

      expect(WebPush).to have_received(:payload_send) { |args|
        expect(JSON.parse(args[:message])["body"].length).to eq(described_class::BODY_LENGTH)
      }
    end

    it "drops a device its push service says is gone" do
      allow(WebPush).to receive(:payload_send).and_raise(
        WebPush::ExpiredSubscription.new(
          http_response(410),
          "fcm.googleapis.com"
        )
      )

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(described_class.count).to eq(0)
      expect(ExternalCall.last).to have_attributes(status: 410)
    end

    it "keeps a device the push service failed to reach, and doesn't raise" do
      allow(WebPush).to receive(:payload_send).and_raise(Errno::ECONNREFUSED)

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(described_class.count).to eq(1)
    end

    it "sends a topic only to the devices that ticked it, and a test to every device" do
      laptop = described_class.create!(
        endpoint: "https://updates.push.services.mozilla.com/xyz",
        p256dh: "p",
        auth: "a",
        topics: %w[sync_succeeded]
      )
      allow(WebPush).to receive(:payload_send) { http_response(201) }

      expect(described_class.notify(title: "t", body: "b", path: "/", topic: "sync_succeeded")).to eq(1)
      expect(WebPush).to have_received(:payload_send).with(hash_including(endpoint: laptop.endpoint)).once
      expect(described_class.notify(title: "t", body: "b", path: "/", topic: "launch_report")).to eq(0)
      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(2)
    end

    it "sends nothing without a key pair" do
      allow(Rails.application.credentials).to receive(:web_push) { nil }
      allow(WebPush).to receive(:payload_send)

      expect(described_class.notify(title: "t", body: "b", path: "/")).to eq(0)
      expect(WebPush).not_to have_received(:payload_send)
    end
  end

  it "starts a device on what wants acting on, including one stored before topics existed" do
    expect(phone.topics).to contain_exactly("sync_failed", "attention")

    described_class.collection.update_one({_id: phone.id}, {"$unset" => {topics: ""}})
    expect(described_class.find(phone.id).wants?("sync_failed")).to be(true)
  end

  it "takes only known topics" do
    expect(phone.tap { |device| device.topics = %w[sync_failed nope] }).not_to be_valid
    expect(phone.tap { |device| device.topics = [] }).to be_valid
  end

  it "takes only an https endpoint, once" do
    expect(described_class.new(
      endpoint: "http://push.example/x",
      p256dh: "p",
      auth: "a"
    )).not_to be_valid
    expect(described_class.new(endpoint: phone.endpoint, p256dh: "p", auth: "a")).not_to be_valid
  end

  it "names a device by its browser and system" do
    expect(phone.device).to eq("Chrome on Android")
    edge = described_class.new(user_agent: "Mozilla/5.0 (Windows NT 10.0) Chrome/131.0 Safari/537.36 Edg/131.0")
    expect(edge.device).to eq("Edge on Windows")
    expect(described_class.new.device).to eq("Unknown device")
  end
end
