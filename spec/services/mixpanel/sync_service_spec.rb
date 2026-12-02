# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::SyncService do
  let(:day) { Date.new(2026, 11, 30) }
  let(:events) { [] }

  before do
    mixpanel_stubs.get("/api/2.0/export") { [200, {}, mixpanel_export(*events)] }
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

  it "keeps a reading only for its value, and no property nothing reads or field left empty" do
    events.push(
      mixpanel_event("LCP", insert_id: "v", metric_value: 2100, metric_rating: "good", metric_id: "v5-1", value: 2100),
      mixpanel_event("page_viewed", insert_id: "p", page_location: "https://harshal-ladhe.in/post/css/grid", page_slug: "grid", "$device" => "iPhone")
    )
    sync
    stored = Mixpanel::Event.collection.find.to_a.index_by { |document| document["_id"] }

    expect(stored["v"].keys).to contain_exactly("_id", "name", "date", "time", "session_id", "device_id", "path", "device", "bot", "props")
    expect(stored["v"]["props"]).to eq("metric_value" => 2100, "metric_rating" => "good")
    expect(stored["p"].keys).not_to include("page_slug", "device_model", "user_id", "utm", "content_tags", "props")
    expect(Mixpanel::Event.find("p")).to have_attributes(device: "mobile", theme: "dark", utm: {}, props: {})
  end

  it "leaves out Mixpanel's own bookkeeping and other hosts' traffic, and marks bots" do
    events.push(
      mixpanel_event("Session Recording Checkpoint", insert_id: "r"),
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

    expect(Mixpanel::DailyVolume.find(day)).to have_attributes(events: 3, kept: 1, replay_ids: ["rep"],
      event_counts: [{"name" => "page_viewed", "count" => 2}, {"name" => "Session Recording Checkpoint", "count" => 1}])
  end

  it "drops events Mixpanel no longer has for a day it synced again" do
    events.push(mixpanel_event("page_viewed", insert_id: "a"), mixpanel_event("share", insert_id: "b"))
    sync
    events.pop

    expect(sync.summary).to eq("0 created, 1 updated, 1 unchanged, 0 failed")
    expect(Mixpanel::Event.pluck(:_id)).to eq(["a"])
    expect(Mixpanel::Session.find("s-1").event_counts).to eq([{"name" => "page_viewed", "count" => 1}])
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
      landing_path: "/post/css/grid", exit_path: "/contact", source: "search", medium: "organic", page_views: 2, unique_pages: 2,
      engaged_seconds: 60, max_scroll_percent: 95, duration_seconds: 180, conversions: ["contact"], rage_clicks: 1,
      replay_ids: ["rep"], engaged: true, number: 1, device_id: "dev-1"
    )
    expect(session.pages.map { |page| page.slice("path", "engaged_seconds", "max_scroll_percent", "last_heading") }).to eq([
      {"path" => "/post/css/grid", "engaged_seconds" => 60, "max_scroll_percent" => 95, "last_heading" => "subgrid"},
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

  it "reports a day that failed and goes on to the next" do
    calls = 0
    mixpanel_stubs.instance_variable_get(:@stack).clear
    mixpanel_stubs.get("/api/2.0/export") do
      calls += 1
      calls <= 5 ? [500, {}, "oops"] : [200, {}, mixpanel_export(mixpanel_event("page_viewed", insert_id: "ok"))]
    end

    result = sync(days: 2)

    expect(result.errors).to eq(["Mixpanel 2026-11-29: oops"])
    expect(Mixpanel::Event.pluck(:_id)).to eq(["ok"])
  end

  it "says when Mixpanel isn't set up" do
    result = described_class.call(client: Mixpanel::Client.new(project_id: nil, username: nil, secret: nil))

    expect(result.errors).to eq([Mixpanel::Client::NOT_CONFIGURED])
  end
end
