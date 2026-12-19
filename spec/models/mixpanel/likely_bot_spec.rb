# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::LikelyBot do
  def sign(**visit)
    described_class.sign({
      page_views: 1,
      conversions: [],
      engaged_seconds: 0,
      country: "US",
      city: "Prineville",
      screen: "1920×1080"
    }.merge(visit))
  end

  it "suspects a brief visit from a data centre town, and a headless browser's screen anywhere" do
    expect(sign).to eq("town")
    expect(sign(country: "IN", city: "Mumbai", screen: "2000×2000", engaged_seconds: 30)).to eq("screen")
  end

  it "keeps a brief visit from anywhere else, and one from such a town that was read, went on or did something" do
    expect(sign(country: "IN", city: "Mumbai")).to be_nil
    expect(sign(country: "GB", city: "Ashburn")).to be_nil
    expect(sign(engaged_seconds: 10)).to be_nil
    expect(sign(page_views: 2, screen: "2000×2000")).to be_nil
    expect(sign(conversions: ["copy"], screen: "2000×2000")).to be_nil
  end

  describe "a synced visit" do
    let(:day) { Date.new(2026, 11, 30) }
    let(:period) { Period.new({from: "2026-11-30", to: "2026-11-30"}) }
    let(:events) do
      [
        mixpanel_event("page_viewed", insert_id: "b", session_id: "s-bot", "$device_id" => "d-bot", "mp_country_code" => "US", "$city" => "Prineville"),
        mixpanel_event("page_viewed", insert_id: "r", session_id: "s-reader", "$device_id" => "d-reader")
      ]
    end

    def sync
      Mixpanel::SyncService.call(days: 1, to: day, client: mixpanel_client)
    end

    before {
      mixpanel_stubs.get("/api/2.0/export") do
        [200, {}, mixpanel_export(*events)]
      end
    }

    it "is left out of the figures, counted on its own, and kept where set against the blog's views" do
      sync
      report = Mixpanel::Report.new(period)

      expect(report.sessions.map(&:id)).to eq(["s-reader"])
      expect(report.events.map(&:id)).to eq(["r"])
      expect(report.likely_bot_sessions).to eq("town" => 1)
      expect(Mixpanel::Summary.new(period).views).to eq(1)
      expect(Mixpanel::Summary.new(period, likely_bots: true).views).to eq(2)
    end

    it "keeps its sign on a resync, and loses it once it reads another page" do
      sync
      sync
      expect(sync.summary).to eq("0 created, 0 updated, 2 unchanged, 0 failed")
      expect(Mixpanel::Event.find("b").bot_sign).to eq("town")

      events << mixpanel_event("page_viewed", insert_id: "b2", session_id: "s-bot", "$device_id" => "d-bot", view_id: "v-2", path: "/about")
      sync

      expect(Mixpanel::Session.find("s-bot").bot_sign).to be_nil
      expect(Mixpanel::Event.where(:bot_sign.ne => nil)).to be_empty
    end
  end
end
