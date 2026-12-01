# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::OauthToken do
  it "stores the tokens encrypted" do
    described_class.store("access_token" => "tok", "refresh_token" => "ref", "expires_in" => 100)

    expect(described_class.current).to have_attributes(access_token: "tok", refresh_token: "ref")
    expect(described_class.collection.find.first.to_s).not_to match(/\b(tok|ref)\b/)
  end

  it "keeps the last refresh token when Yandex sends none" do
    described_class.store("access_token" => "tok", "refresh_token" => "ref")
    described_class.store("access_token" => "tok2")

    expect(described_class.current).to have_attributes(access_token: "tok2", refresh_token: "ref")
    expect(described_class.count).to eq(1)
  end

  it "counts a token this environment can't decrypt as none" do
    described_class.store("access_token" => "tok").set(encrypted_access_token: "another environment's")

    expect(described_class.current).to be_nil
  end
end
