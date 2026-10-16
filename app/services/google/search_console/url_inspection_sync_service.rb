# encoding: UTF-8

module Google
  module SearchConsole
    # So a crawled page's indexed flag follows Google's verdict without being
    # copied by hand.
    class UrlInspectionSyncService
      INSPECT_URL = "https://searchconsole.googleapis.com/v1/urlInspection/index:inspect"
      # Google allows 2,000 inspections a day per property; this re-checks a
      # small blog every few days while leaving room for inspecting by hand.
      DEFAULT_LIMIT = 100
      # A refused token or an exhausted quota fails every page alike, so the
      # run stops instead of spending the rest of the batch on the same error.
      MAX_CONSECUTIVE_ERRORS = 3
      # Images listed in the sitemap, inspected after each batch's pages, so
      # a blog's hundred or so covers are all checked within a week while
      # pages keep the bulk of the quota.
      IMAGE_LIMIT = 20

      class << self
        def call(...)
          new(...).call
        end
      end

      def initialize(options = {})
        @limit = options.fetch(:limit, DEFAULT_LIMIT).to_i.clamp(1..)
        @site = options.fetch(:site) { Rails.application.credentials.dig(:google, :search_console_site) }
        @client = options.fetch(:client) { ApiClient.new(scope: SyncService::SCOPE) }
      end

      def call
        result = SyncResult.empty
        return result unless configured?(result)

        # Locked, so two runs don't spend the day's quota inspecting the same pages.
        synced = SyncLock.hold("google/search_console/url_inspections") do
          inspect_each(pages_due, result) { |page| inspect_page(page, result) } &&
            inspect_each(images_due, result) { |image| inspect_image(image, result) }
        end
        result.errors << "URL inspection: another sync is already running, so this one was skipped" unless synced
        result
      end

      # Entries just published, and ones still not indexed a few days on, so
      # a new post's verdict is known the day it goes out rather than
      # whenever the daily batch gets to it. Locked like a batch, since it
      # spends the same quota.
      def inspect_new_entries
        result = SyncResult.empty
        return result unless configured?(result)

        synced = SyncLock.hold("google/search_console/url_inspections") do
          inspect_each(NewEntries.new.pages_due.first(@limit), result) { |page| inspect_page(page, result) }
        end
        result.errors << "URL inspection: another sync is already running, so this one was skipped" unless synced
        result
      end

      # For a check that can't wait for its turn in the daily batches.
      # Outside the lock, since one inspection can't spend the quota a batch
      # would.
      def inspect_now(page)
        result = SyncResult.empty
        inspect_page(page, result) if configured?(result)
        result
      rescue ApiClient::Error => e
        result.errors << "URL inspection of #{page.url}: #{e.message}"
        result
      end

      private

      # Returns false when it stops early, so a quota already spent on pages
      # isn't spent again failing on images.
      def inspect_each(records, result)
        consecutive_errors = 0
        records.each do |record|
          yield record
          consecutive_errors = 0
        rescue ApiClient::Error => e
          result.errors << "URL inspection of #{record.url}: #{e.message}"
          return false if (consecutive_errors += 1) >= MAX_CONSECUTIVE_ERRORS
        end
        true
      end

      def configured?(result)
        result.errors << ApiClient::NOT_CONFIGURED unless @client.configured?
        result.errors << "No Search Console site configured (credentials google.search_console_site)" if @site.blank?
        result.errors.empty?
      end

      # Pages waiting on an indexing request first, so the day it lands is
      # the day it's seen; then new entries Google hasn't indexed yet; then
      # never-inspected and stalest, so the daily batches work through the
      # whole blog in turn.
      def pages_due
        requested = CrawledPage.index_requested.order(index_requested_at: :asc).limit(@limit).to_a
        requested |= NewEntries.new.not_indexed.filter_map(&:page)
        requested = requested.first(@limit)
        # MongoDB reads a limit of 0 as no limit at all.
        return requested if requested.size >= @limit

        uninspected = CrawledPage.not_in(_id: UrlInspection.distinct(:crawled_page_id)).nin(_id: requested.map(&:id))
          .order(url: :asc).limit(@limit - requested.size).to_a
        due = requested + uninspected
        return due if due.size >= @limit

        stale = UrlInspection.nin(crawled_page_id: due.map(&:id)).order(inspected_at: :asc).limit(@limit - due.size)
          .includes(:crawled_page).filter_map(&:crawled_page)
        due + stale
      end

      # Never-inspected first, so a new cover gets its first verdict before
      # covers Google has already judged are checked again.
      def images_due
        uninspected = CrawledImage.not_in(_id: ImageInspection.distinct(:crawled_image_id))
          .order(last_modified_at: :desc, url: :asc).limit(IMAGE_LIMIT).to_a
        return uninspected if uninspected.size >= IMAGE_LIMIT

        uninspected + ImageInspection.order(inspected_at: :asc).limit(IMAGE_LIMIT - uninspected.size)
          .includes(:crawled_image).filter_map(&:crawled_image)
      end

      # Only the index status: rich results and canonicals are about pages.
      def inspect_image(image, result)
        inspection_result = @client.post(INSPECT_URL, {inspectionUrl: image.url, siteUrl: @site}).fetch("inspectionResult", {})
        index = inspection_result.fetch("indexStatusResult", {})
        inspection = image.image_inspection || image.build_image_inspection
        inspection.assign_attributes(
          inspected_at: Time.current, inspection_link: inspection_result["inspectionResultLink"],
          verdict: index["verdict"], coverage_state: index["coverageState"], robots_txt_state: index["robotsTxtState"],
          indexing_state: index["indexingState"], page_fetch_state: index["pageFetchState"],
          last_crawled_at: (Time.iso8601(index["lastCrawlTime"]) if index["lastCrawlTime"].present?)
        )

        outcome = inspection.new_record? ? :created : :updated
        if inspection.save
          result[outcome] += 1
        else
          result.errors << "#{image.url}: #{inspection.errors.full_messages.to_sentence}"
        end
      end

      def inspect_page(page, result)
        inspection_result = @client.post(INSPECT_URL, {inspectionUrl: page.url, siteUrl: @site}).fetch("inspectionResult", {})
        inspection = page.url_inspection || page.build_url_inspection
        crawled_before = inspection.last_crawled_at
        checked_before = inspection.inspected_at unless inspection.indexed?
        was_indexed = inspection.indexed?
        inspection.assign_attributes(attributes_from(inspection_result))
        # Never once the last inspection had a crawl, so a recrawl can't pass
        # for a first one.
        inspection.first_crawled_at ||= inspection.last_crawled_at if crawled_before.nil?
        stamp_indexed(inspection, checked_before) if inspection.indexed? && inspection.first_indexed_at.nil?
        # A first indexing isn't a return. Unset otherwise, so a query for the
        # field finds only pages that really came back.
        inspection.reindexed_at = inspection.inspected_at if inspection.persisted? && !was_indexed && inspection.indexed? &&
          inspection.first_indexed_at.present?

        outcome = inspection.new_record? ? :created : :updated
        if inspection.save
          result[outcome] += 1
          # Just these fields, so an old row that no longer passes validation
          # is still kept in step. An indexed page's request has landed.
          changes = {}
          changes[:indexed] = inspection.indexed? unless page.indexed == inspection.indexed?
          changes[:index_requested_at] = nil if inspection.indexed? && page.index_requested_at
          page.set(**changes) if changes.any?
        else
          result.errors << "#{page.url}: #{inspection.errors.full_messages.to_sentence}"
        end
      end

      # Read before the inspection is overwritten, since no past verdicts are
      # kept to date it from later.
      def stamp_indexed(inspection, checked_before)
        inspection.first_indexed_at = inspection.inspected_at
        inspection.indexed_after = checked_before
      end

      def attributes_from(inspection_result)
        index = inspection_result.fetch("indexStatusResult", {})
        rich = inspection_result.fetch("richResultsResult", {})
        {
          inspected_at: Time.current, inspection_link: inspection_result["inspectionResultLink"],
          verdict: index["verdict"], coverage_state: index["coverageState"], robots_txt_state: index["robotsTxtState"],
          indexing_state: index["indexingState"], page_fetch_state: index["pageFetchState"], crawled_as: index["crawledAs"],
          last_crawled_at: (Time.iso8601(index["lastCrawlTime"]) if index["lastCrawlTime"].present?),
          google_canonical: index["googleCanonical"], user_canonical: index["userCanonical"],
          sitemaps: Array(index["sitemap"]), referring_urls: Array(index["referringUrls"]),
          rich_results_verdict: rich["verdict"],
          rich_results: Array(rich["detectedItems"]).map do |detected|
            {
              "type" => detected["richResultType"],
              "items" => Array(detected["items"]).map do |item|
                {"name" => item["name"], "issues" => Array(item["issues"]).map { |issue| {"message" => issue["issueMessage"], "severity" => issue["severity"]} }}
              end
            }
          end
        }
      end
    end
  end
end
