# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::SyncService do
  let(:day) { Date.new(2026, 11, 30) }
  let(:events) { [] }

  before do
    mixpanel_stubs.get("/api/2.0/export") do
      [200, {}, mixpanel_export(*events)]
    end
  end

  def sync(days: 1)
    described_class.call(days: days, to: day, client: mixpanel_client)
  end

  def at(minutes)
    Time.zone.parse("2026-11-30 10:00") + minutes.minutes
  end

  it "stores each event once by its insert id, however often it is exported or synced" do
    events.push(mixpanel_event("page_viewed", insert_id: "a", current_page_title: "Grid"), mixpanel_event("page_viewed", insert_id: "a", current_page_title: "Grid"))

    expect(sync.summary).to eq("1 created, 0 updated, 0 unchanged, 0 failed")
    expect(sync.summary).to eq("0 created, 0 updated, 1 unchanged, 0 failed")
    expect(Mixpanel::Event.count).to eq(1)
    expect(Mixpanel::Event.find("a")).to have_attributes(name: "page_viewed", date: day, path: "/post/css/grid", country: "IN", device: "desktop", page_title: "Grid")
  end

  it "keeps what each event itself says, and the element a click was on" do
    events.push(
      mixpanel_event("newsletter_form_error", insert_id: "e", form_source: "article_end", error_message: "You're already subscribed!"),
      mixpanel_event("$mp_dead_click", insert_id: "c", "$el_tag_name" => "p", "$el_classes" => ["lead", ""], "$el_id" => "intro")
    )
    sync

    expect(Mixpanel::Event.find("e").props).to eq("form_source" => "article_end", "error_message" => "You're already subscribed!")
    expect(Mixpanel::Event.find("c").props).to include("element" => "p#intro.lead")
  end

  it "keeps a visit's first sight of each newsletter form, dropping the rest even when they were stored before" do
    events.push(
      mixpanel_event("newsletter_form_seen", time: at(0), insert_id: "f1", form_source: "footer"),
      mixpanel_event("newsletter_form_seen", time: at(2), insert_id: "f2", form_source: "footer"),
      mixpanel_event("newsletter_form_seen", time: at(1), insert_id: "a1", form_source: "article_end"),
      mixpanel_event("newsletter_form_seen", time: at(3), insert_id: "o1", form_source: "footer", session_id: "s-2")
    )
    Mixpanel::Event.create!(
      _id: "f2",
      name: "newsletter_form_seen",
      date: day,
      session_id: "s-1"
    )
    sync

    expect(Mixpanel::Event.pluck(:_id)).to contain_exactly("f1", "a1", "o1")
  end

  it "keeps a reading only for its value, and no property nothing reads or field left empty" do
    events.push(
      mixpanel_event("LCP", insert_id: "v", metric_value: 2100, metric_rating: "good", metric_id: "v5-1", value: 2100),
      mixpanel_event("page_viewed", insert_id: "p", page_location: "https://harshal-ladhe.in/post/css/grid", page_slug: "grid", "$device" => "iPhone")
    )
    sync
    stored = Mixpanel::Event.collection.find.to_a.index_by do |document|
      document["_id"]
    end

    expect(stored["v"].keys).to contain_exactly("_id", "name", "date", "time", "session_id", "device_id", "path", "device", "bot", "props")
    expect(stored["v"]["props"]).to eq("metric_value" => 2100, "metric_rating" => "good")
    expect(stored["p"].keys).not_to include("page_slug", "device_model", "user_id", "utm", "content_tags", "props")
    expect(Mixpanel::Event.find("p")).to have_attributes(device: "mobile", theme: "dark", utm: {}, props: {})
  end

  it "keeps a visit's details only on the events it opens with and a page's only on its view, and the session still has them" do
    page = {
      content_group: "post",
      content_category: "css",
      content_tags: "grid",
      page_type: "post",
      referrer_source: "search",
      "$referrer" => "https://www.google.com/",
      "$referring_domain" => "www.google.com",
      "$city" => "Pune",
      prefers_dark: true
    }
    events.push(
      mixpanel_event("js_error", time: at(0), insert_id: "err", error_message: "boom", **page),
      mixpanel_event("session_started", time: at(0), insert_id: "start", **page),
      mixpanel_event("page_viewed", time: at(0), insert_id: "view", current_page_title: "Grid", **page),
      mixpanel_event("share", time: at(1), insert_id: "share", method: "copy", **page)
    )
    sync
    stored = Mixpanel::Event.collection.find.to_a.index_by do |document|
      document["_id"]
    end
    visit = %w[referrer referring_domain initial_source city browser os screen theme prefers_dark]
    page_fields = %w[page_title page_type content_group content_category content_tags]

    expect(stored["view"].keys).to include(*visit, *page_fields)
    expect(stored["start"].keys).to include(*visit)
    expect(stored["start"].keys).not_to include(*page_fields)
    %w[err share].each do |id|
      expect(stored[id].keys).not_to include(*visit, *page_fields)
      expect(stored[id].keys).to include("session_id", "device_id", "distinct_id", "path", "country", "device", "consent_status")
    end
    expect(stored.values.flat_map do |document|
      [*document.keys, *document["props"].to_h.keys]
    end).not_to include("referrer_source")

    session = Mixpanel::Session.find("s-1")
    expect(session).to have_attributes(
      source: "search",
      referring_domain: "www.google.com",
      city: "Pune",
      browser: "Chrome",
      os: "Linux",
      screen: "1920×1080",
      theme: "dark",
      prefers_dark: true,
      consent_status: "default"
    )
    expect(session.pages.map do |row|
      row.slice("path", "title", "content_group")
    end)
      .to eq([
        {
          "path" => "/post/css/grid",
          "title" => "Grid",
          "content_group" => "post"
        }
      ])
  end

  it "stores no session field left empty, but keeps false and zero" do
    events.push(mixpanel_event("page_viewed", time: at(0), insert_id: "view"))
    sync
    stored = Mixpanel::Session.collection.find(_id: "s-1").first

    expect(stored.reject do |key, value|
      key == "_id" ||
        !(value.nil? || (value.respond_to?(:empty?) && value.empty?))
    end).to be_empty
    expect(stored.keys).not_to include("user_id", "utm", "conversions", "search_terms", "replay_ids")
    expect(stored).to include("bot" => false, "rage_clicks" => 0, "engaged" => false)
    expect(Mixpanel::Session.find("s-1")).to have_attributes(user_id: nil, utm: {}, conversions: [], search_terms: [])
  end

  it "leaves out Mixpanel's own bookkeeping, heatmap clicks, what the blog no longer sends and other hosts' traffic, and marks bots" do
    events.push(
      mixpanel_event("Session Recording Checkpoint", insert_id: "r"),
      mixpanel_event("$mp_click", insert_id: "heatmap", "$el_tag_name" => "a"),
      mixpanel_event("entry_dwell_time_completed", insert_id: "dwell", dwell_time_seconds: 40),
      mixpanel_event("FCP", insert_id: "fcp", metric_value: 900, metric_rating: "good"),
      mixpanel_event("page_viewed", insert_id: "local", "$current_url" => "http://localhost:3000/"),
      mixpanel_event("page_viewed", insert_id: "bot", "$actor_type" => "bot", "$actor_name" => "DuckDuckBot")
    )
    sync

    expect(Mixpanel::Event.pluck(:_id)).to eq(["bot"])
    expect(Mixpanel::Event.find("bot")).to have_attributes(bot: true, bot_name: "DuckDuckBot")
  end

  it "counts every event Mixpanel received for the day, the ones left out included" do
    events.push(
      mixpanel_event("page_viewed", insert_id: "a", "$mp_replay_id" => "rep"),
      mixpanel_event("Session Recording Checkpoint", insert_id: "r", "$mp_replay_id" => "rep"),
      mixpanel_event("page_viewed", insert_id: "local", "$current_url" => "http://localhost:3000/")
    )
    sync

    expect(Mixpanel::DailyVolume.find(day)).to have_attributes(
      events: 3,
      kept: 1,
      replay_ids: ["rep"],
      event_counts: [
        {"name" => "page_viewed", "count" => 2},
        {"name" => "Session Recording Checkpoint", "count" => 1}
      ]
    )
  end

  it "keeps events Mixpanel no longer has for a day it synced again" do
    events.push(mixpanel_event("page_viewed", insert_id: "a"), mixpanel_event("share", insert_id: "b"))
    sync
    events.pop

    expect(sync.summary).to eq("0 created, 0 updated, 1 unchanged, 0 failed")
    expect(Mixpanel::Event.pluck(:_id)).to contain_exactly("a", "b")
    expect(Mixpanel::Session.find("s-1").page_views).to eq(1)
    expect(Mixpanel::Session.find("s-1").conversions).not_to be_empty
  end

  it "files an event under the day it was here, though Mixpanel exports it with the UTC day before" do
    early = Time.zone.parse("2026-12-01 02:16")
    Mixpanel::Event.create!(
      _id: "a",
      name: "page_viewed",
      date: day,
      time: early,
      session_id: "s-1"
    )
    events.push(mixpanel_event("page_viewed", time: early, insert_id: "a"))
    sync

    expect(Mixpanel::Event.find("a")).to have_attributes(date: Date.new(2026, 12, 1), time: early)
    expect(Mixpanel::Session.find("s-1").date).to eq(Date.new(2026, 12, 1))
  end

  it "builds each session's pages in order, with how each was read and what was done" do
    events.push(
      mixpanel_event("session_started", time: at(0), initial_source: "search", initial_medium: "organic", first_landing_page: "https://harshal-ladhe.in/post/css/grid"),
      mixpanel_event("page_viewed", time: at(0), current_page_title: "Grid"),
      mixpanel_event("page_leave", time: at(1), view_id: "v1", path: "/post/css/grid", engaged_seconds: 40, max_scroll_percent: 60, exit_type: "hidden"),
      mixpanel_event("page_leave", time: at(2), view_id: "v1", path: "/post/css/grid", engaged_seconds: 20, max_scroll_percent: 95, last_heading: "subgrid", exit_type: "navigation"),
      mixpanel_event("page_viewed", time: at(2), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", current_page_title: "Contact"),
      mixpanel_event("contact_form_submitted", time: at(3), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact"),
      mixpanel_event("$mp_rage_click", time: at(3), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", "$mp_replay_id" => "rep")
    )
    sync

    session = Mixpanel::Session.find("s-1")
    expect(session).to have_attributes(
      landing_path: "/post/css/grid",
      exit_path: "/contact",
      source: "search",
      medium: "organic",
      page_views: 2,
      engaged_seconds: 60,
      max_scroll_percent: 95,
      duration_seconds: 180,
      conversions: ["contact"],
      rage_clicks: 1,
      replay_ids: ["rep"],
      engaged: true,
      number: 1,
      device_id: "dev-1"
    )
    expect(session.pages.map do |page|
      page.slice("path", "engaged_seconds", "max_scroll_percent", "last_heading")
    end).to eq([
      {
        "path" => "/post/css/grid",
        "engaged_seconds" => 60,
        "max_scroll_percent" => 95,
        "last_heading" => "subgrid"
      },
      {"path" => "/contact", "engaged_seconds" => 0, "max_scroll_percent" => 0}
    ])
  end

  it "numbers a device's sessions in order, so a return is told from a first visit" do
    events.push(
      mixpanel_event("page_viewed", time: at(60), session_id: "later"),
      mixpanel_event("page_viewed", time: at(0), session_id: "first")
    )
    sync

    expect(Mixpanel::Session.find("first").number).to eq(1)
    expect(Mixpanel::Session.find("later")).to be_returning
  end

  it "ends at Mixpanel's day, which is UTC, while it's already tomorrow in India" do
    asked = []
    client = instance_double(Mixpanel::Client, configured?: true)
    allow(client).to receive(:export) { |date| asked << date; [] }

    travel_to(Time.utc(2026, 11, 30, 20, 0)) do
      described_class.call(days: 2, client: client)
    end
    expect(asked).to eq([Date.new(2026, 11, 29), Date.new(2026, 11, 30)])
  end

  it "reports a day that failed and goes on to the next" do
    calls = 0
    mixpanel_stubs.instance_variable_get(:@stack).clear
    mixpanel_stubs.get("/api/2.0/export") do
      calls += 1
      if calls <= 5
        [500, {}, "oops"]
      else
        [200, {}, mixpanel_export(mixpanel_event("page_viewed", insert_id: "ok"))]
      end
    end

    result = sync(days: 2)

    expect(result.errors).to eq(["Mixpanel 2026-11-29: oops"])
    expect(Mixpanel::Event.pluck(:_id)).to eq(["ok"])
  end

  context "when this hour's export queries are mostly spent" do
    before do
      events.push(mixpanel_event("page_viewed", insert_id: "ok"))
      allow(Mixpanel::Quota).to receive(:new).and_return(instance_double(Mixpanel::Quota, exports_left: left))
    end

    context "with fewer left than days asked" do
      let(:left) { 2 }

      it "syncs only the newest days, and says so" do
        exports = []
        mixpanel_stubs.instance_variable_get(:@stack).clear
        mixpanel_stubs.get("/api/2.0/export") do |env|
          exports << env.params["from_date"]
          [200, {}, mixpanel_export(*events)]
        end

        result = sync(days: 5)

        expect(exports).to eq(%w[2026-11-29 2026-11-30])
        expect(result.errors).to eq(["Mixpanel: only 2 export queries left this hour, so only the last 2 of 5 days were synced"])
        expect(result).not_to be_failed
      end
    end

    context "with none left" do
      let(:left) { 0 }

      it "asks Mixpanel for nothing" do
        result = sync(days: 3)

        expect(Mixpanel::Event.count).to eq(0)
        expect(result.errors.first).to start_with("Mixpanel: no export queries left this hour")
        expect(result).to be_failed
      end
    end
  end

  it "says when Mixpanel isn't set up" do
    result = described_class.call(client: Mixpanel::Client.new(
      project_id: nil,
      username: nil,
      secret: nil
    ))

    expect(result.errors).to eq([Mixpanel::Client::NOT_CONFIGURED])
  end
end
