# encoding: UTF-8

require "rails_helper"

RSpec.describe "Brave", type: :request do
  def page(path, **status)
    SitemapPage.create!(url: "https://harshal-ladhe.in/post/#{path}", last_modified_at: Time.utc(2026, 12, 1)).tap do |page|
      Brave::PageStatus.create!(sitemap_page: page, **status) if status.any?
    end
  end

  def html = Nokogiri::HTML5(response.body)

  def rows = html.css("tbody tr").map { |row| row.text.squish }

  describe "index status" do
    before do
      page("found", found: true, checked_at: 1.day.ago)
      page("missing", found: false, checked_at: 1.day.ago)
      page("new")
    end

    it "lists how each page stands, and narrows by it" do
      get brave_index_statuses_path
      expect(rows).to contain_exactly(/found Found/, /missing Not found/, /new Not checked/)

      {"found" => "/post/found", "not_found" => "/post/missing", "unchecked" => "/post/new"}.each do |state, path|
        get brave_index_statuses_path(state: state)
        expect(rows).to contain_exactly(include(path))
      end
    end

    it "exports the list" do
      get brave_index_statuses_path(format: :csv, state: "found")

      expect(CSV.parse(response.body).last.values_at(0, 1, 3)).to eq(["https://harshal-ladhe.in/post/found", "Found", "Already in Brave"])
    end

    it "queues a sync" do
      post sync_brave_index_statuses_path

      expect(Brave::IndexSyncJob).to have_been_enqueued.with(request_id: SyncRequest.latest("brave_index").id.to_s)
    end

    it "checks the quota with Brave on asking, and shows what's left" do
      client = instance_double(Brave::ApiClient, setup_problem: nil)
      allow(Brave::ApiClient).to receive(:new).and_return(client)
      allow(client).to receive(:search) { Brave::Quota.count_search({}) }

      post check_quota_brave_index_statuses_path
      follow_redirect!

      expect(html.text.squish).to include("999 of 1,000", "Brave accepted the key and answered")
    end

    it "shows why Brave refused" do
      allow(Rails.application.credentials).to receive(:dig).and_call_original
      allow(Rails.application.credentials).to receive(:dig).with(:brave, :api_key).and_return(nil)

      post check_quota_brave_index_statuses_path
      follow_redirect!

      expect(html.text).to include("credentials brave.api_key")
    end
  end

  describe "URL submission" do
    it "marks the ticked pages as submitted, and undoes it" do
      due = page("due")
      page("there", found: true)

      get brave_submissions_path(status: "due")
      expect(html.at_css("section[aria-labelledby=submit-next]").text).to include("/post/due")
      expect(html.at_css("#bulk-submitted")).to be_present
      expect(html.css("input[name='ids[]'][type=checkbox]").map { |box| box["value"] }).to eq([due.id.to_s])

      post brave_submissions_path, params: {ids: [due.id.to_s]}
      get brave_submissions_path(status: "submitted")
      expect(html.at_css("form[action='#{brave_submission_path(due)}']")).to be_present

      delete brave_submission_path(due)
      expect(Brave::PageStatus.page_ids_in(Brave::PageStatus::DUE)).to eq([due.id])
    end

    it "asks for a page when none is ticked" do
      post brave_submissions_path

      expect(flash[:alert]).to eq("Select the pages you submitted first.")
    end
  end

  describe "visits" do
    it "says when there are no figures" do
      get brave_visits_path

      expect(html.text).to include("No Mixpanel figures")
    end

    it "shows the visits and where they landed" do
      travel_to(Time.zone.parse("2026-12-19 12:00")) do
        Mixpanel::Event.create!(_id: "e", name: "page_viewed", date: Date.new(2026, 12, 15), session_id: "a")
        Mixpanel::Session.create!(_id: "a", device_id: "a", date: Date.new(2026, 12, 15), referring_domain: "search.brave.com", landing_path: "/post/a")

        get brave_visits_path(from: "2026-12-10", to: "2026-12-18")
        expect(html.text.squish).to include("1 visit from Brave search", "/post/a")

        get brave_visits_path(format: :csv, from: "2026-12-10", to: "2026-12-18")
        expect(response.body).to include("2026-12-15,1")
      end
    end
  end
end
