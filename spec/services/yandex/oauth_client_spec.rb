# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::OauthClient do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new(url: described_class::BASE_URL) do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  end
  let(:client) { described_class.new(
    client_id: "id",
    client_secret: "shh",
    connection: connection
  ) }

  it "exchanges a code for a token of this environment's own" do
    stubs.post("/token") do |env|
      expect(URI.decode_www_form(env.body).to_h).to include(
        "grant_type" => "authorization_code",
        "code" => "1234567",
        "client_id" => "id",
        "client_secret" => "shh",
        "device_id" => "harshal-ladhe-backend-test"
      )
      [200, {}, {access_token: "tok"}.to_json]
    end

    expect(client.exchange("1234567")).to eq("access_token" => "tok")
  end

  it "says why Yandex refused" do
    stubs.post("/token") do
      [400, {}, {error: "invalid_grant", error_description: "Code has expired"}.to_json]
    end

    expect { client.exchange("1") }.to raise_error(Yandex::ApiClient::Error, "invalid_grant: Code has expired (HTTP 400)")
  end

  it "asks for a code shown on Yandex's own page" do
    expect(client.authorize_url).to include("response_type=code", "client_id=id", "redirect_uri=https%3A%2F%2Foauth.yandex.com%2Fverification_code")
  end
end
