# encoding: UTF-8

module Google
  module SearchConsole
    # So whether a page is indexed follows Google's verdict without being
    # copied by hand.
    class UrlInspectionSyncService
      extend Callable
      include InspectionBatch

      # Google allows 2,000 inspections a day per property; this re-checks a
      # small blog every few days while leaving room for inspecting by hand.
      DEFAULT_LIMIT = 100
      # Above the 7 seconds a page averages, so a run over the whole blog
      # doesn't outlast its lock and let a second one spend the same quota.
      TIME_PER_PAGE = 12.seconds

      def call
        result = SyncResult.empty
        return result unless configured?(result)

        # Locked, so two runs don't spend the day's quota inspecting the same pages.
        synced = SyncLock.hold("google/search_console/url_inspections", ttl: [SyncLock::TTL, @limit * TIME_PER_PAGE].max) do
          inspect_each(pages_due, result, "URL inspection") do |page|
            inspect_page(page, result)
          end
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
          inspect_each(NewEntries.new.pages_due.first(@limit), result, "URL inspection") do |page|
            inspect_page(page, result)
          end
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

      # Pages waiting on an indexing request first, so the day it lands is
      # the day it's seen; then new entries Google hasn't indexed yet; then
      # never-inspected and stalest, so the daily batches work through the
      # whole blog in turn. Pages gone from the sitemap would only spend the
      # quota.
      def pages_due
        listed = SitemapPage.in_sitemap.pluck(:_id)
        requested = IndexRequest.in(sitemap_page_id: listed).order(requested_at: :asc).limit(@limit).includes(:sitemap_page).filter_map(&:sitemap_page)
        requested |= NewEntries.new.not_indexed.filter_map(&:page)
        requested = requested.first(@limit)
        # MongoDB reads a limit of 0 as no limit at all.
        return requested if requested.size >= @limit

        uninspected = SitemapPage.in_sitemap.not_in(_id: UrlInspection.distinct(:sitemap_page_id)).nin(_id: requested.map(&:id))
          .order(url: :asc).limit(@limit - requested.size).to_a
        due = requested + uninspected
        return due if due.size >= @limit

        stale = UrlInspection.in(sitemap_page_id: listed - due.map(&:id)).order(inspected_at: :asc).limit(@limit - due.size)
          .includes(:sitemap_page).filter_map(&:sitemap_page)
        due + stale
      end

      def inspect_page(page, result)
        inspection_result = inspection_result_for(page.url)
        inspection = page.url_inspection || page.build_url_inspection
        crawled_before = inspection.last_crawled_at
        checked_before = inspection.inspected_at unless inspection.indexed?
        # Judged before the first indexing is stamped, or that would pass for a return.
        dropped_out = inspection.first_indexed_at.present? &&
                        !inspection.indexed?
        inspection.assign_attributes(attributes_from(inspection_result))
        # Never once the last inspection had a crawl, so a recrawl can't pass
        # for a first one.
        inspection.first_crawled_at ||= inspection.last_crawled_at if crawled_before.nil?
        if inspection.indexed? && inspection.first_indexed_at.nil?
          stamp_indexed(inspection, checked_before)
        end
        # Unset otherwise, so a query for the field finds only pages that
        # really came back.
        if dropped_out && inspection.indexed?
          inspection.reindexed_at = inspection.inspected_at
        end

        outcome = inspection.new_record? ? :created : :updated
        if inspection.save
          result[outcome] += 1
          # An indexed page's request has done its job, and would otherwise
          # keep the page first in line.
          IndexRequest.where(sitemap_page_id: page.id).delete_all if inspection.indexed?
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
          inspected_at: Time.current,
          inspection_link: inspection_result["inspectionResultLink"],
          verdict: index["verdict"],
          coverage_state: index["coverageState"],
          robots_txt_state: index["robotsTxtState"],
          indexing_state: index["indexingState"],
          page_fetch_state: index["pageFetchState"],
          crawled_as: index["crawledAs"],
          last_crawled_at: (Time.iso8601(index["lastCrawlTime"]) if index["lastCrawlTime"].present?),
          google_canonical: index["googleCanonical"],
          user_canonical: index["userCanonical"],
          sitemaps: Array(index["sitemap"]),
          referring_urls: Array(index["referringUrls"]),
          rich_results_verdict: rich["verdict"],
          rich_results: Array(rich["detectedItems"]).map do |detected|
            {
              "type" => detected["richResultType"],
              "items" => Array(detected["items"]).map do |item|
                {
                  "name" => item["name"],
                  "issues" => Array(item["issues"]).map do |issue|
                    {
                      "message" => issue["issueMessage"],
                      "severity" => issue["severity"]
                    }
                  end
                }
              end
            }
          end
        }
      end
    end
  end
end
