# encoding: UTF-8

require "rails_helper"

RSpec.describe MonitoringReview do
  describe ".clear" do
    it "deletes request logs and external calls from before today, keeping today's" do
      travel_to Time.zone.parse("2026-11-23 05:30") do
        old = 1.hour.ago.beginning_of_day - 1.minute
        RequestLog.create!(
          uri: "/old",
          request_method: "GET",
          status: 200,
          created_at: old
        )
        RequestLog.create!(
          uri: "/new",
          request_method: "GET",
          status: 200,
          created_at: 1.minute.ago
        )
        ExternalCall.create!(
          service: "Search Console",
          http_method: "GET",
          url: "https://a.test/",
          status: 200,
          created_at: old
        )

        expect(described_class.clear).to eq(request_logs: 1, external_calls: 1, sync_requests: 0)
        expect(RequestLog.pluck(:uri)).to eq(["/new"])
      end
    end

    it "deletes sync requests from before yesterday, keeping each kind's last completed run and any since" do
      travel_to Time.zone.parse("2026-11-23 05:30") do
        sync = ->(kind, status, at) do
          time = Time.zone.parse(at)
          SyncRequest.create!(
            kind: kind,
            status: status,
            created_at: time,
            finished_at: time
          )
        end
        sync.("feed", "failed", "2026-11-18 08:00")
        sync.("feed", "succeeded", "2026-11-21 08:00")
        kept = [
          sync.("feed", "failed", "2026-11-22 08:00"),
          sync.("feed", "succeeded", "2026-11-23 01:00"),
          sync.("sitemap", "partial", "2026-11-10 08:00"),
          sync.("sitemap", "failed", "2026-11-11 08:00"),
          sync.("sitemap", "failed", "2026-11-12 08:00"),
          sync.("safe_browsing", "failed", "2026-11-12 08:00")
        ]
        retired = sync.("feed", "succeeded", "2026-11-12 08:00")
        SyncRequest.where(id: retired.id).update_all(kind: "dropped")

        expect(described_class.clear).to include(sync_requests: 3)
        expect(SyncRequest.pluck(:id)).to match_array(kept.map(&:id))
      end
    end
  end
end
