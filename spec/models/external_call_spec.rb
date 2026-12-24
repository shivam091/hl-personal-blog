# encoding: UTF-8

require "rails_helper"

RSpec.describe ExternalCall do
  describe ".redact_urls" do
    it "masks secret parameters in every URL a message names, and leaves the rest" do
      message = "403 for GET https://api.example.com/v1?q=css&api_key=one, then https://other.example.com/?token=two"
      expected = "403 for GET https://api.example.com/v1?q=css&api_key=%5BFILTERED%5D, then https://other.example.com/?token=%5BFILTERED%5D"

      expect(described_class.redact_urls(message)).to eq(expected)
      expect(described_class.redact_urls("timeout")).to eq("timeout")
      expect(described_class.redact_urls(nil)).to be_nil
    end
  end

  describe ".redact_stored" do
    it "masks keys in errors stored before they were masked, and counts the calls changed" do
      leaked = described_class.create!(
        service: "PageSpeed Insights",
        http_method: "GET",
        url: "https://www.googleapis.com/x",
        error: "403 for GET https://www.googleapis.com/x?key=secret-key"
      )
      clean = described_class.create!(
        service: "Blog sitemap",
        http_method: "GET",
        url: "https://blog.example.com/sitemap.xml",
        error: "404 for GET https://blog.example.com/sitemap.xml"
      )

      expect(described_class.redact_stored).to eq(1)
      expect(leaked.reload.error).to eq("403 for GET https://www.googleapis.com/x?key=%5BFILTERED%5D")
      expect(clean.reload.error).to eq("404 for GET https://blog.example.com/sitemap.xml")
    end
  end
end
