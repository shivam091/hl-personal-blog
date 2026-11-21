# encoding: UTF-8

require "rails_helper"

RSpec.describe "Mixpanel reports", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-01 12:00")) { example.run }
  }

  let(:period) { {from: "2026-11-01", to: "2026-11-30"} }

  def page
    Nokogiri::HTML5(response.body)
  end

  def at(minutes)
    Time.zone.parse("2026-11-30 10:00") + minutes.minutes
  end

  def store(*events)
    mixpanel_stubs.get("/api/2.0/export") do
      [200, {}, mixpanel_export(*events)]
    end
    Mixpanel::SyncService.call(days: 1, to: Date.new(2026, 11, 30), client: mixpanel_client)
  end

  it "says so before anything has synced" do
    get mixpanel_overview_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("No Mixpanel events yet.")
  end

  context "with a stored visit" do
    before do
      store(
        mixpanel_event("session_started", time: at(0), initial_source: "search", first_landing_page: "https://harshal-ladhe.in/post/css/grid"),
        mixpanel_event("page_viewed", time: at(0), current_page_title: "Grid", referrer_source: "search", "$referring_domain" => "www.google.com"),
        mixpanel_event("post_scroll_depth_reached", time: at(1), scroll_percent: 50, post_id: "grid"),
        mixpanel_event("page_leave", time: at(2), view_id: "v1", path: "/post/css/grid", engaged_seconds: 70, max_scroll_percent: 80, last_heading: "subgrid"),
        mixpanel_event("LCP", time: at(0), metric_value: 2400, metric_rating: "good", path: "/post/css/grid"),
        mixpanel_event("view_search_results", time: at(2), search_term: "flexbox", results_count: 3),
        mixpanel_event("page_viewed", time: at(3), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", current_page_title: "Contact"),
        mixpanel_event("contact_form_seen", time: at(3), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", form_source: "contact"),
        mixpanel_event("contact_form_submitted", time: at(4), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", form_source: "contact", time_to_submit_seconds: 40),
        mixpanel_event("$mp_dead_click", time: at(4), path: "/contact", "$current_url" => "https://harshal-ladhe.in/contact", "$el_tag_name" => "p", "$mp_replay_id" => "rep"),
        mixpanel_event("share", time: at(1), event_label: "X (Twitter)", method: "social")
      )
    end

    it "switches the overview's charts apart from each other" do
      get mixpanel_overview_path(**period, quality_by: "week")

      labels = page.css("section[aria-labelledby=daily] [role=img], section[aria-labelledby=quality] [role=img]").map do |chart|
        chart["aria-label"]
      end
      expect(labels).to contain_exactly(a_string_ending_with("per day"), a_string_starting_with("Sessions per week"))
      expect(page.at_css("nav[aria-label=Period] a")["href"]).to include("quality_by=week")
    end

    {
      "overview" => :mixpanel_overview_path,
      "pages" => :mixpanel_pages_path,
      "acquisition" => :mixpanel_acquisition_path,
      "conversions" => :mixpanel_conversions_path,
      "retention" => :mixpanel_retention_path,
      "interactions" => :mixpanel_interactions_path,
      "search" => :mixpanel_search_path,
      "web vitals" => :mixpanel_web_vitals_path,
      "issues" => :mixpanel_issues_path,
      "events" => :mixpanel_events_path,
      "visitors" => :mixpanel_visitors_path
    }.each do |name, route|
      it "shows the #{name} report" do
        get public_send(route, **period)

        expect(response).to have_http_status(:ok)
        expect(page.css("h1").text).to be_present
      end
    end

    it "lists sessions, each opening onto its pages and each page onto its events" do
      get mixpanel_sessions_path(**period)

      session = page.at_css("tbody[data-session='s-1']")
      expect(session.text).to include("search", "Contact", "Grid")
      pages = session.at_css("tr[id^='session-']").css("> td > .inner-table > table > tbody > tr:not([data-page-events])")
      expect(pages.map { |row| row.css("td")[1].text.squish }).to eq(["Grid /post/css/grid", "Contact /contact"])
      expect(pages.first.text).to include("1m 10s", "80%", "#subgrid")
      expect(session.at_css("[data-page-events='/contact']").text).to include("contact_form_submitted", "$mp_dead_click")
    end

    it "filters sessions by what they achieved and by a page they visited" do
      get mixpanel_sessions_path(goal: "newsletter", **period)
      expect(page.css("tbody[data-session]")).to be_empty

      get mixpanel_sessions_path(goal: "contact", page: "/contact", **period)
      expect(page.css("tbody[data-session]").size).to eq(1)
    end

    it "lists only sessions that converted, though one without conversions doesn't store the field" do
      Mixpanel::Event.create!(
        _id: "other",
        name: "page_viewed",
        date: Date.new(2026, 11, 30),
        time: at(10),
        session_id: "s-2",
        device_id: "dev-2",
        path: "/"
      )
      Mixpanel::Session.rebuild(["s-2"])
      expect(Mixpanel::Session.collection.find(_id: "s-2").first.keys).not_to include("conversions")

      get mixpanel_sessions_path(converted: "1", **period)
      expect(page.css("tbody[data-session]").map { |row| row["data-session"] }).to eq(["s-1"])
    end

    it "shows a session's whole timeline and a visitor's visits" do
      get mixpanel_session_path("s-1")
      expect(page.text).to include("Every event", "contact_form_submitted", "flexbox")

      get mixpanel_visitor_path("dev-1")
      expect(page.text).to include("1 visit")
    end

    it "breaks an event down by its properties" do
      get mixpanel_event_path("share", **period)

      expect(page.text).to include("X (Twitter)", "social")
    end

    it "exports the daily figures" do
      get mixpanel_overview_path(format: :csv, **period)

      expect(response.body.lines.last).to start_with("2026-11-30,1,1,2,1,1,70")
    end
  end

  it "counts this app's calls against Mixpanel's limits" do
    ExternalCall.create!(
      service: "Mixpanel",
      http_method: "GET",
      url: "https://data.mixpanel.com/api/2.0/export?project_id=1",
      status: 429,
      error: "rate limit exceeded"
    )

    get mixpanel_quota_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include("Export queries per hour", "1 of 60", "rate limit exceeded")
  end

  it "measures the month's events and replays against the plan" do
    # Back into November, still inside the file's own travel.
    travel_to(Time.zone.parse("2026-11-30 12:00"))
    store(mixpanel_event("page_viewed", "$mp_replay_id" => "rep"), mixpanel_event("$identify"))

    get mixpanel_usage_path

    expect(response).to have_http_status(:ok)
    expect(page.text).to include(
      "Events this month",
      "2 of 1,000,000",
      "999,998",
      "Session replays this month",
      "1 of 10,000",
      "Export queries per hour",
      "$identify"
    )
  end

  it "queues a sync of the days chosen" do
    expect { post mixpanel_sync_path(days: 7) }.to change {
      SyncRequest.where(kind: "mixpanel").count
    }.by(1)
    expect(SyncRequest.last.days).to eq(7)
  end
end
