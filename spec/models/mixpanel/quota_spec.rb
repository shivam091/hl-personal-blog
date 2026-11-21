# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Quota do
  let(:now) { Time.zone.parse("2026-12-08 10:30") }

  def call(path, at:, service: "Mixpanel")
    ExternalCall.create!(
      service: service,
      http_method: "GET",
      url: "https://data.mixpanel.com#{path}?project_id=1",
      host: "data.mixpanel.com",
      status: 200,
      created_at: at
    )
  end

  describe "#exports_left" do
    it "counts only the last hour's export queries, against a share of the limit" do
      3.times { call("/api/2.0/export", at: now - 10.minutes) }
      call("/api/2.0/export", at: now - 2.hours)
      call("/api/app/projects/1/annotations", at: now - 5.minutes)
      call("/api/2.0/export", at: now - 5.minutes, service: "Search Console")

      expect(described_class.new.exports_left(now: now)).to eq(48 - 3)
    end

    it "never reads below zero" do
      50.times { call("/api/2.0/export", at: now - 1.minute) }

      expect(described_class.new.exports_left(now: now)).to eq(0)
    end
  end
end
