# encoding: UTF-8

require "rails_helper"

RSpec.describe "Notifications", type: :request do
  let(:subscription_json) do
    {endpoint: "https://fcm.googleapis.com/fcm/send/abc", expirationTime: nil, keys: {p256dh: "p", auth: "a"}}
  end

  before { allow(Rails.application.credentials).to receive(:web_push) { {public_key: "BPub", private_key: "priv"} } }

  it "offers this device a switch, with the public key to subscribe with" do
    get push_subscriptions_path

    switch = Nokogiri::HTML5(response.body).at_css("[data-controller=push-subscription]")
    expect(switch["data-push-subscription-public-key-value"]).to eq("BPub")
    expect(response.body).to include("None turned on yet.")
  end

  it "says how to set up the keys when there are none" do
    allow(Rails.application.credentials).to receive(:web_push).and_return(nil)

    get push_subscriptions_path

    expect(response.body).to include("WebPush.generate_key")
    expect(response.body).not_to include("data-controller=\"push-subscription\"")
  end

  it "stores the browser's subscription, refreshing its keys when subscribed again" do
    headers = {"User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) Firefox/133.0"}
    post push_subscriptions_path, params: subscription_json, as: :json, headers: headers
    expect(response).to have_http_status(:created)

    post push_subscriptions_path, params: subscription_json.deep_merge(keys: {auth: "b"}), as: :json, headers: headers

    expect(PushSubscription.count).to eq(1)
    expect(PushSubscription.first).to have_attributes(auth: "b", device: "Firefox on macOS")
    get push_subscriptions_path
    expect(response.body).to include("Firefox on macOS")
  end

  it "turns down a subscription that isn't https" do
    post push_subscriptions_path, params: subscription_json.merge(endpoint: "http://push.example/x"), as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(PushSubscription.count).to eq(0)
  end

  it "keeps the keys out of the request log" do
    post push_subscriptions_path, params: subscription_json, as: :json

    params = RequestLog.order(created_at: :desc).first.query_params
    expect(params.dig("keys", "auth")).to eq("[FILTERED]")
    expect(params.dig("keys", "p256dh")).to eq("[FILTERED]")
  end

  it "turns a device off from the list or from the device itself" do
    listed = PushSubscription.create!(endpoint: subscription_json[:endpoint], p256dh: "p", auth: "a")
    this_device = PushSubscription.create!(endpoint: "https://web.push.apple.com/xyz", p256dh: "p", auth: "a")

    delete push_subscription_path(listed)
    expect(response).to redirect_to(push_subscriptions_path)

    delete unsubscribe_push_subscriptions_path, params: {endpoint: this_device.endpoint}, as: :json
    expect(response).to have_http_status(:no_content)
    expect(PushSubscription.count).to eq(0)
  end

  it "sends a test, and says so when nothing could be reached" do
    allow(PushSubscription).to receive(:notify).and_return(2, 0)

    post send_test_push_subscriptions_path
    follow_redirect!
    expect(response.body).to include("Sent a test to 2 devices.")

    post send_test_push_subscriptions_path
    follow_redirect!
    expect(response.body).to include("No device could be reached.")
  end

  it "is for the signed-in admin only", :signed_out do
    post push_subscriptions_path, params: subscription_json, as: :json

    expect(response).to redirect_to(new_session_path)
    expect(PushSubscription.count).to eq(0)
  end
end
