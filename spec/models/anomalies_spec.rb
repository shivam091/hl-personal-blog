# encoding: UTF-8

require "rails_helper"

RSpec.describe Anomalies do
  let(:today) { Date.new(2026, 10, 12) }

  around { |example|
    travel_to(today.in_time_zone.change(hour: 12)) { example.run }
  }

  subject(:anomalies) { described_class.new(today: today) }

  before { RequestLog.delete_all }

  def titles
    anomalies.flags.map(&:title)
  end

  def views_on(counts)
    PageView.collection.insert_one(
      "_id" => "/a",
      "slug" => "/a",
      "countriesByDay" => counts.transform_values do |count|
        {"IN" => count}
      end
    )
  end

  # Four weeks back from here all fall after BlogStats::VIEWS_SINCE.
  context "with views" do
    let(:today) { Date.new(2027, 1, 11) }

    it "flags nothing on an ordinary day" do
      views_on("2027-01-10" => 20, "2027-01-03" => 20, "2026-12-27" => 20, "2026-12-20" => 20, "2026-12-13" => 20)

      expect(anomalies).not_to be_any
    end

    it "flags views far above or below the same weekday's usual" do
      views_on("2027-01-10" => 90, "2027-01-03" => 20, "2026-12-27" => 20, "2026-12-20" => 20, "2026-12-13" => 20)
      expect(titles).to eq(["Views spiked yesterday"])
      expect(anomalies.flags.first.detail).to eq("90 views against a usual 20 on a Sunday.")
    end

    it "flags a drop in views, but not on a handful" do
      views_on("2027-01-10" => 5, "2027-01-03" => 20, "2026-12-27" => 20, "2026-12-20" => 20, "2026-12-13" => 20)
      expect(titles).to eq(["Views dropped yesterday"])

      PageView.delete_all
      views_on("2027-01-10" => 1, "2027-01-03" => 4, "2026-12-27" => 4)
      expect(described_class.new(today: today).flags).to be_empty
    end

    it "judges only by weeks since the blog's own views began, and not at all with too few" do
      views_on("2026-12-26" => 90, "2026-12-19" => 20, "2026-12-12" => 20, "2026-12-05" => 500)
      expect(described_class.new(today: Date.new(2026, 12, 27)).flags.first.detail).to eq("90 views against a usual 20 on a Saturday.")

      PageView.delete_all
      views_on("2026-12-16" => 90, "2026-12-09" => 20, "2026-12-02" => 500)
      expect(described_class.new(today: Date.new(2026, 12, 17)).flags).to be_empty
    end
  end

  it "flags search clicks falling week on week, from the latest synced day" do
    (0..13).each do |back|
      Google::SearchConsole::Stat.create!(
        date: Date.new(2026, 10, 9) - back,
        clicks: back < 7 ? 1 : 10,
        impressions: 100,
        position: 5.0
      )
    end

    expect(titles).to eq(["Google search clicks fell"])
    expect(anomalies.flags.first.detail).to eq("7 clicks in the week to 9 Oct, 2026, down from 70 the week before.")
  end

  it "flags Bing's and Yandex's clicks falling too, each linking to its own insights" do
    (0..13).each do |back|
      [Bing::Stat, Yandex::Stat].each do |stat|
        stat.create!(
          report: "site",
          date: Date.new(2026, 10, 9) - back,
          clicks: back < 7 ? 1 : 10,
          impressions: 100
        )
      end
    end

    expect(titles).to eq(["Bing search clicks fell", "Yandex search clicks fell"])
    expect(anomalies.flags.map { |flag| flag.path.first }).to eq(%i[reports_bing_insights_path reports_yandex_insights_path])
  end

  it "flags search impressions falling though clicks hold" do
    (0..13).each do |back|
      Google::SearchConsole::Stat.create!(
        date: Date.new(2026, 10, 9) - back,
        clicks: 10,
        impressions: back < 7 ? 10 : 100,
        position: 5.0
      )
    end

    expect(titles).to eq(["Google search impressions fell"])
    expect(anomalies.flags.first.detail).to eq("70 impressions in the week to 9 Oct, 2026, down from 700 the week before.")
  end

  it "flags AI clicks falling, but not from weeks uploaded without them" do
    ai_days(10, 10)
    expect(described_class.new(today: today).flags).to be_empty

    days = Google::SearchConsole::GenerativeAiStat.order(date: :asc).to_a
    days.each_with_index { |day, index| day.update!(clicks: index < 7 ? 3 : 1) }
    expect(titles).to eq(["Google AI clicks fell"])
  end

  def ai_days(first_week, second_week, last: Date.new(2026, 10, 8))
    ((last - 13)..last).each_with_index do |date, index|
      Google::SearchConsole::GenerativeAiStat.create!(
        search_type: "Web",
        date: date,
        impressions: index < 7 ? first_week : second_week
      )
    end
  end

  it "flags AI impressions falling or jumping between the latest two uploaded weeks, however long ago they end" do
    ai_days(10, 4)
    expect(titles).to eq(["Google AI impressions fell"])
    expect(anomalies.flags.first.detail).to eq("28 AI impressions in the week to #{I18n.l(Date.new(2026, 10, 8))}, against 70 the week before.")

    Google::SearchConsole::GenerativeAiStat.delete_all
    ai_days(5, 10)
    expect(described_class.new(today: today).flags.map(&:title)).to eq(["Google AI impressions jumped"])
  end

  it "leaves AI impressions alone with too few, or a week not wholly uploaded" do
    ai_days(2, 1)
    expect(titles).to be_empty

    Google::SearchConsole::GenerativeAiStat.delete_all
    ai_days(10, 4)
    Google::SearchConsole::GenerativeAiStat.where(date: Date.new(2026, 9, 28)).delete_all
    expect(described_class.new(today: today).flags.map(&:title)).to be_empty
  end

  context "with consent recorded" do
    def consent_day(day, views: 100, pending: 10, shown: 30, answered: 25, mixpanel: 80)
      PageView.collection.update_one(
        {"_id" => "/c"},
        {
          "$set" => {
            "slug" => "/c",
            "countriesByDay.#{day.iso8601}" => {"IN" => views},
            "consentByDay.#{day.iso8601}" => {
              "granted" => views - pending,
              "pending" => pending
            }
          }
        },
        upsert: true
      )
      ConsentChoice.collection.insert_one(
        "_id" => day.iso8601,
        "day" => day.iso8601,
        "countries" => {
          "GB" => {"shown" => shown, "granted" => answered, "denied" => 0}
        }
      )
      mixpanel_views("/c", mixpanel, date: day)
    end

    before {
      (Date.new(2026, 10, 1)..Date.new(2026, 10, 10)).each do |day|
        consent_day(day)
      end
    }

    it "flags Mixpanel missing more views, the banner showing less and more banners unanswered than usual" do
      consent_day(Date.new(2026, 10, 11), mixpanel: 40, pending: 40, shown: 30, answered: 1)
      mixpanel_synced(Date.new(2026, 10, 12))

      flags = anomalies.flags.select do |flag|
        flag.path.first == :reports_consent_path
      end
      expect(flags.map(&:title)).to eq(["Mixpanel is missing more views than usual", "The cookie banner is showing less", "More banners are going unanswered"])
      expect(flags.first.detail).to eq("Yesterday, Mixpanel counted 40% of our views, against a usual 80%.")
      expect(flags.second.detail).to eq("Yesterday, 30 banners for 40 views from readers it should ask, 0.75 per view against a usual 3.00.")
      expect(flags.first.path).to eq([
        :reports_consent_path,
        {from: "2026-10-11", to: "2026-10-11"}
      ])
    end

    it "flags nothing about consent on an ordinary day" do
      consent_day(Date.new(2026, 10, 11))
      mixpanel_synced(Date.new(2026, 10, 12))

      expect(anomalies.flags.map(&:path).map(&:first)).not_to include(:reports_consent_path)
    end

    # A sync stores the day it runs on only up to then, so until a later day is synced the last hours are missing.
    it "leaves Mixpanel's share alone until Mixpanel has synced the day whole" do
      consent_day(Date.new(2026, 10, 11), mixpanel: 40)

      expect(anomalies.flags.map(&:title)).not_to include("Mixpanel is missing more views than usual")
    end
  end

  it "flags a sync whose last runs all failed" do
    2.times do |run|
      SyncRequest.create!(
        kind: "safe_browsing",
        status: "failed",
        finished_at: run.hours.ago
      )
    end
    SyncRequest.create!(kind: "feed", status: "failed", finished_at: 1.hour.ago)
    SyncRequest.create!(
      kind: "feed",
      status: "succeeded",
      finished_at: 2.hours.ago
    )

    expect(titles).to eq(["Link safety sync keeps failing"])
  end

  it "flags a failing service, server errors and unsafe links" do
    10.times do |n|
      ExternalCall.create!(
        service: "Search Console",
        http_method: "GET",
        url: "https://example.com/",
        status: n < 3 ? 500 : 200
      )
    end
    RequestLog.create!(
      uri: "https://admin.example.com/",
      request_method: "GET",
      status: 500
    )
    RequestLog.create!(
      uri: "http://localhost:3000/",
      request_method: "GET",
      status: 500
    )
    Google::SafeBrowsing::LinkCheck.create!(
      url: "https://bad.example.com/",
      threat_types: ["MALWARE"]
    )

    expect(titles).to eq(["Search Console is failing", "Server errors", "Unsafe outbound links"])
    expect(anomalies.flags.second.detail).to eq("1 request failed with a 5xx status in the last 24 hours.")
  end
end
