# encoding: UTF-8

require "rails_helper"

RSpec.describe ExternalCall do
  describe ".redact_urls" do
    it "masks secret parameters in every URL a message names, and leaves the rest" do
      message = "403 for GET https://api.example.com/v1?q=css&api_key=one, then https://other.example.com/?token=two"

      expect(described_class.redact_urls(message))
        .to eq("403 for GET https://api.example.com/v1?q=css&api_key=%5BFILTERED%5D, then https://other.example.com/?token=%5BFILTERED%5D")
      expect(described_class.redact_urls("timeout")).to eq("timeout")
      expect(described_class.redact_urls(nil)).to be_nil
    end
  end
end
