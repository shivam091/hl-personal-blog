# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::SiteStatus do
  let(:client) { instance_double(Yandex::ApiClient) }

  def check(status)
    allow(client).to receive(:data_status).and_return(status)
    described_class.check(client)
  end

  it "waits until the data is first there, and never again after" do
    expect(check("NOT_LOADED")).to be_waiting
    expect(check("OK")).not_to be_waiting
    expect(check("NOT_LOADED")).not_to be_waiting
    expect(described_class.count).to eq(1)
  end

  it "keeps the last answer when Yandex can't be asked" do
    check("NOT_LOADED")
    allow(client).to receive(:data_status).and_raise(Yandex::ApiClient::Error, "timeout")

    expect(described_class.check(client)).to be_waiting
  end

  it "excuses only refusals for not being ready" do
    site = check("NOT_LOADED")

    expect(site.excuses?(Yandex::ApiClient::NotReady.new("not ready"))).to be(true)
    expect(site.excuses?(Yandex::ApiClient::Error.new("nope"))).to be(false)
  end
end
