# encoding: UTF-8

require "rails_helper"

RSpec.describe "Sitemap pages", type: :request do
  def page
    Nokogiri::HTML5(response.body)
  end

  describe "GET /sitemap-pages" do
    def listed
      page.css("table tbody tr").map do |row|
        row.at_css("a[target=_blank]")["href"]
      end
    end

    let!(:older) { SitemapPage.create!(
      url: "https://example.com/post/older",
      last_modified_at: Time.utc(2026, 11, 1)
    ) }
    let!(:newer) { SitemapPage.create!(
      url: "https://example.com/snippet/newer",
      last_modified_at: Time.utc(2026, 12, 1)
    ) }
    let!(:gone) do
      SitemapPage.create!(
        url: "https://example.com/post/gone",
        last_modified_at: Time.utc(2026, 10, 1),
        removed_from_sitemap_at: Time.utc(2026, 12, 5)
      )
    end

    before { SitemapImage.create!(
      url: "https://example.com/newer.webp",
      page_url: newer.url,
      last_modified_at: newer.last_modified_at
    ) }

    it "lists every page, latest change first, with its images linked to the images tab" do
      get sitemap_pages_path

      expect(response).to have_http_status(:ok)
      expect(listed).to eq([newer.url, older.url, gone.url])
      expect(page.at_css("nav[aria-label=Sitemap] a[aria-current=page]").text.squish).to eq("Pages 3")
      expect(page.css("table tbody tr").first.at_css("a[aria-label='1 image on /snippet/newer']")["href"])
        .to eq(sitemap_images_path(on: newer.url, on_match: "exact"))
    end

    it "sorts, searches and filters by status" do
      get sitemap_pages_path(sort: "url", direction: "asc")
      expect(listed).to eq([gone.url, older.url, newer.url])

      get sitemap_pages_path(q: "/post/")
      expect(listed).to eq([older.url, gone.url])

      get sitemap_pages_path(status: "listed")
      expect(listed).to eq([newer.url, older.url])

      get sitemap_pages_path(status: "removed")
      expect(listed).to eq([gone.url])

      get sitemap_pages_path(status: "with_images")
      expect(listed).to eq([newer.url])

      get sitemap_pages_path(modified_from: "2026-10-15", modified_to: "2026-11-15")
      expect(listed).to eq([older.url])
    end

    it "links a page to its views only when it has some" do
      PageView.collection.insert_one("_id" => "/post/older", "slug" => "/post/older")

      get sitemap_pages_path

      expect(page.css("table tbody a[href^='/page-views/']").map do |link|
        link["href"]
      end).to eq([page_view_path("/post/older")])
    end

    it "exports every matching page as CSV" do
      get sitemap_pages_path(format: :csv, q: "/snippet/")

      expect(CSV.parse(response.body)).to eq([SitemapPage::CSV_HEADERS, [newer.url, "1", "2026-12-01T00:00:00Z", nil]])
    end

    it "shows an empty state" do
      SitemapPage.delete_all
      get sitemap_pages_path
      expect(response.body).to include("No pages yet. Sync the sitemap.")
    end
  end

  describe "POST /sitemap-pages/sync" do
    it "queues a sitemap sync from the list" do
      get sitemap_pages_path
      expect(response.body).to include("Sync sitemap")

      expect { post sync_sitemap_pages_path }.to change(SyncRequest, :count).by(1)
      expect(SyncSitemapJob).to have_been_enqueued.with(request_id: SyncRequest.find_by(kind: "sitemap", trigger: "admin").id.to_s)
      expect(response).to redirect_to(sitemap_pages_path)
      expect(flash[:notice]).to start_with("Syncing pages from the sitemap in the background.")
    end

    it "flags a sitemap sync in progress" do
      SyncRequest.create!(kind: "sitemap", status: "running")

      get sitemap_pages_path

      expect(response.body).to include("Sync in progress")
    end

    it "resyncs with the sitemap's own job" do
      post resync_sync_request_path(SyncRequest.create!(
        kind: "sitemap",
        status: "failed"
      ))

      expect(SyncSitemapJob).to have_been_enqueued.with(request_id: SyncRequest.find_by(trigger: "resync").id.to_s)
    end
  end
end
