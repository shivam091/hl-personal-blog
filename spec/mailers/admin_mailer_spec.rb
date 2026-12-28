# encoding: UTF-8

require "rails_helper"

RSpec.describe AdminMailer, type: :mailer do
  # So specs don't depend on whatever the local credentials hold (CI has none).
  before do
    ActionMailer::Base.deliveries.clear
    allow(Rails.application.credentials).to receive(:dig).and_call_original
    allow(Rails.application.credentials).to receive(:dig).with(:mailer, :from) {
      "Blog <blog@domain.com>"
    }
    allow(Rails.application.credentials).to receive(:dig).with(:mailer, :notify_to) {
      "me@domain.com"
    }
  end

  describe "#launch_report" do
    it "sets each measure beside the typical entry's, linking to the page in the admin" do
      entry = FeedEntry.create!(
        url: "https://blog.example.com/post/new/",
        name: "New <post>",
        type: "post",
        published_at: Time.zone.parse("2026-10-13 09:00"),
        last_modified_at: Time.zone.parse("2026-10-13 09:00")
      )
      report = LaunchReport.new(entry, 7, today: Date.new(2026, 10, 20))
      allow(report).to receive(:measures) do
        [
          LaunchReport::Measure.new(
            label: "Views",
            value: 60,
            typical: 20,
            settled: true
          ),
          LaunchReport::Measure.new(
            label: "Search clicks",
            value: 4,
            typical: nil,
            settled: false
          ),
          LaunchReport::Measure.new(
            label: "Mixpanel views",
            value: 30,
            typical: 10,
            settled: true
          )
        ]
      end
      allow(report).to receive(:mixpanel_share).and_return(0.5)

      message = described_class.launch_report(report).message
      html = message.html_part.body.to_s
      text = message.text_part.body.to_s

      expect(ActionMailer::Base.deliveries).to eq([message])
      expect(message.to).to eq(["me@domain.com"])
      expect(message.subject).to eq("Day 7: New <post> is ahead of the typical entry")
      expect(html).to include("New &lt;post&gt;", "300%", "(so far)", 'href="http://example.com/page-views/%2Fpost%2Fnew"')
      expect(text).to include(
        "- Views: 60, typical 20",
        "- Search clicks: 4 (so far), typical unknown",
        "Mixpanel's share of its views: 50%"
      )
      expect(html).to include("Mixpanel's share of its views: 50%")
    end
  end

  describe "#attention" do
    it "lists every item, each linking back to where to look in the admin" do
      anomalies = instance_double(Anomalies, flags: [
        Anomalies::Flag.new(
          level: :warning,
          icon: "search",
          title: "Search clicks fell",
          detail: "10 clicks, down from 40.",
          path: [
            :reports_google_insights_path,
            {from: "2026-10-01", to: "2026-10-07"}
          ]
        ),
        Anomalies::Flag.new(
          level: :warning,
          icon: "alert-triangle",
          title: "Server errors",
          detail: "2 requests failed.",
          path: [:reports_requests_path, {}]
        )
      ])

      message = described_class.attention(anomalies).message

      expect(message.subject).to eq("Needs attention: 2 things need attention")
      expect(message.html_part.body.to_s).to include(
        "Search clicks fell",
        'href="http://example.com/reports/google-insights?from=2026-10-01&amp;to=2026-10-07"',
        'href="http://example.com/reports/requests"'
      )
      expect(message.text_part.body.to_s).to include(
        "- Server errors: 2 requests failed.",
        "  http://example.com/reports/requests"
      )
    end

    it "names the one item in the subject when there's only one" do
      anomalies = instance_double(Anomalies, flags: [
        Anomalies::Flag.new(
          level: :info,
          icon: "trending-up",
          title: "Views spiked yesterday",
          detail: "90 views.",
          path: [:page_views_path, {}]
        )
      ])

      expect(described_class.attention(anomalies).message.subject).to eq("Needs attention: Views spiked yesterday")
    end
  end

  # Sent on Saturday, so it names the day of the clear rather than "tomorrow".
  describe "#monitoring_review" do
    it "counts the last 7 days' requests and failures and says the logs go on Monday" do
      travel_to Time.zone.parse("2026-11-28 09:30") do
        RequestLog.create!(
          uri: "/boom",
          request_method: "GET",
          status: 500,
          created_at: 1.day.ago
        )
        RequestLog.create!(
          uri: "/old",
          request_method: "GET",
          status: 200,
          created_at: 9.days.ago
        )
        ExternalCall.create!(
          service: "Search Console",
          http_method: "GET",
          url: "https://a.test/",
          status: 503,
          created_at: 2.days.ago
        )
        SyncRequest.create!(
          kind: "feed",
          status: "failed",
          created_at: 2.days.ago
        )
        SyncRequest.create!(
          kind: "feed",
          status: "succeeded",
          created_at: 1.day.ago
        )

        message = described_class.monitoring_review.message

        expect(message.subject).to eq("Review the monitoring data before Monday's clear")
        [message.html_part.body.to_s, message.text_part.body.to_s].each do |body|
          expect(body).to include(
            "cleared on Monday at 00:00 UTC",
            "1 request in the last 7 days, 1 with a server error",
            "1 external call, 1 failed",
            "2 syncs, 1 failed or with errors",
            "http://example.com/sync-requests"
          )
          expect(body).not_to include("tomorrow")
        end
      end
    end
  end
end
