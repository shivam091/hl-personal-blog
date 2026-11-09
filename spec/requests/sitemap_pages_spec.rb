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

  describe "PATCH /sitemap-pages/:id/request-indexing" do
    it "marks a page not yet indexed, without calling Google" do
      sitemap_page = SitemapPage.create!(
        url: "https://example.com/post",
        last_modified_at: 1.day.ago
      )

      patch request_indexing_sitemap_page_path(sitemap_page)

      expect(sitemap_page.reload.index_request.requested_at).to be_within(1.minute).of(Time.current)
      expect(flash[:notice]).to eq("Marked https://example.com/post as requested in Search Console. It's marked indexed once an inspection finds it in Google.")
    end

    it "moves the mark to now when a page is requested again" do
      sitemap_page = SitemapPage.create!(
        url: "https://example.com/post",
        last_modified_at: 1.day.ago
      )
      Google::SearchConsole::IndexRequest.create!(
        sitemap_page: sitemap_page,
        requested_at: 3.days.ago
      )

      patch request_indexing_sitemap_page_path(sitemap_page)

      expect(Google::SearchConsole::IndexRequest.count).to eq(1)
      expect(sitemap_page.reload.index_request.requested_at).to be_within(1.minute).of(Time.current)
    end

    it "says so when the page is already indexed" do
      indexed = SitemapPage.create!(
        url: "https://example.com/old",
        last_modified_at: 1.day.ago
      )
      Google::SearchConsole::UrlInspection.create!(
        sitemap_page: indexed,
        verdict: "PASS"
      )

      patch request_indexing_sitemap_page_path(indexed)

      expect(indexed.reload.index_request).to be_nil
      expect(flash[:notice]).to eq("https://example.com/old is already indexed.")
    end
  end

  describe "POST /sitemap-pages/:id/inspect" do
    let(:sitemap_page) { SitemapPage.create!(
      url: "https://example.com/post",
      last_modified_at: 1.day.ago
    ) }

    it "inspects the page now and opens Google's verdict" do
      service = instance_double(Google::SearchConsole::UrlInspectionSyncService)
      allow(Google::SearchConsole::UrlInspectionSyncService).to receive(:new) {
        service
      }
      allow(service).to receive(:inspect_now).with(sitemap_page) do
        Google::SearchConsole::UrlInspection.create!(
          sitemap_page: sitemap_page,
          verdict: "PASS",
          inspected_at: Time.current
        )
        SyncResult.new(1, 0, 0, [])
      end

      post inspect_url_sitemap_page_path(sitemap_page)

      expect(response).to redirect_to(google_search_console_url_inspection_path(sitemap_page.reload.url_inspection))
      expect(flash[:notice]).to eq("Inspected https://example.com/post just now.")
    end

    it "says why when Google couldn't be asked" do
      service = instance_double(
        Google::SearchConsole::UrlInspectionSyncService,
        inspect_now: SyncResult.new(
          0,
          0,
          0,
          ["URL inspection of https://example.com/post: quota exhausted"]
        )
      )
      allow(Google::SearchConsole::UrlInspectionSyncService).to receive(:new) {
        service
      }

      post inspect_url_sitemap_page_path(sitemap_page), headers: {"HTTP_REFERER" => google_search_console_url_inspections_url}

      expect(response).to redirect_to(google_search_console_url_inspections_url)
      expect(flash[:alert]).to eq("Couldn't inspect https://example.com/post: URL inspection of https://example.com/post: quota exhausted")
    end
  end

  describe "pages not inspected yet" do
    it "lists them on URL inspection, latest change first, each with an inspect button" do
      older = SitemapPage.create!(
        url: "https://example.com/older",
        last_modified_at: 3.days.ago
      )
      newer = SitemapPage.create!(
        url: "https://example.com/newer",
        last_modified_at: 1.day.ago
      )
      inspected = SitemapPage.create!(
        url: "https://example.com/inspected",
        last_modified_at: 1.day.ago
      )
      Google::SearchConsole::UrlInspection.create!(
        sitemap_page: inspected,
        verdict: "PASS",
        inspected_at: Time.current
      )

      get google_search_console_url_inspections_path

      html = Nokogiri::HTML5(response.body)
      card = html.at_css("section[aria-labelledby=not-inspected]")
      expect(card.css("tbody tr").map { |row| row.at_css("td").text.squish }).to eq(%w[/newer /older])
      expect(card.at_css("form[action='#{inspect_url_sitemap_page_path(newer)}']")).to be_present
      expect(card.at_css("form[action='#{inspect_url_sitemap_page_path(older)}']")).to be_present
      expect(html.at_css("a[href='#not-inspected']").text).to eq("2 sitemap pages not inspected yet.")
    end

    it "leaves the card out when every page has been inspected" do
      inspected = SitemapPage.create!(
        url: "https://example.com/inspected",
        last_modified_at: 1.day.ago
      )
      Google::SearchConsole::UrlInspection.create!(
        sitemap_page: inspected,
        verdict: "PASS",
        inspected_at: Time.current
      )

      get google_search_console_url_inspections_path

      expect(Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=not-inspected]")).to be_nil
    end
  end
end
