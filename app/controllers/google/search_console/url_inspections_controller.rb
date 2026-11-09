# encoding: UTF-8

module Google
  module SearchConsole
    class UrlInspectionsController < ApplicationController
      SEARCH_FIELDS = [
        Filtering::RelatedContains.new(
          :q,
          field: :sitemap_page_id,
          label: "URL contains",
          model: SitemapPage,
          model_field: :url,
          placeholder: "e.g. /post/ or css-grid"
        ),
        Filtering::Contains.new(
          :coverage,
          field: :coverage_state,
          label: "Coverage contains",
          placeholder: "e.g. Crawled or redirect"
        ),
        Filtering::DateRange.new(
          :crawled,
          field: :last_crawled_at,
          label: "Last crawled"
        ),
        Filtering::DateRange.new(
          :indexed,
          field: :first_indexed_at,
          label: "First indexed"
        ),
        Filtering::DateRange.new(
          :inspected,
          field: :inspected_at,
          label: "Inspected"
        ),
        Filtering::Condition.new(
          :issue,
          label: "Issue",
          conditions: {
            "canonical" => [
              "Google chose another canonical",
              {
                :google_canonical.nin => [nil, ""],
                :user_canonical.nin => [nil, ""],
                "$expr" => {"$ne" => ["$google_canonical", "$user_canonical"]}
              }
            ],
            "rich_results" => ["Rich result issues", {:rich_results_verdict.in => %w[FAIL PARTIAL]}],
            "no_rich_results" => ["No rich results detected", {"rich_results.0" => {"$exists" => false}}],
            "no_sitemap" => ["Not in a sitemap", {"sitemaps.0" => {"$exists" => false}}]
          }
        )
      ].freeze
      VERDICT_TABS = Filtering::Tabs.new(
        :verdict,
        field: :verdict,
        label: "Filter by verdict",
        choices: {
          "pass" => ["Indexed", "PASS"],
          "neutral" => ["Excluded", "NEUTRAL"],
          "fail" => ["Error", "FAIL"],
          "partial" => ["Partial", "PARTIAL"]
        }
      )
      UNINSPECTED_SHOWN = 10
      LIST_LAYOUT = "url_inspections"

      def index
        @layout = list_layout
        @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
        @sorting = @layout.sorting(params)
        inspections = @sorting.apply(@filtering.apply(UrlInspection.all)).includes(:sitemap_page)

        respond_to do |format|
          format.html do
            @pagination = @layout.pagination(inspections, params)
            @url_inspections = @pagination.records
            @tab_counts = @filtering.tab_counts(UrlInspection.all)
            # Newest change first, since a page just published or edited is the
            # one likeliest to be waited on.
            uninspected = SitemapPage.in_sitemap.not_in(_id: UrlInspection.distinct(:sitemap_page_id))
            @uninspected_count = uninspected.count
            @uninspected = uninspected.order(last_modified_at: :desc).limit(UNINSPECTED_SHOWN).to_a
            @new_entries = NewEntries.new.not_indexed
            # Searched but not narrowed to a verdict, so excluded pages can be
            # compared with indexed ones.
            @coverage_counts = UrlInspection.coverage_counts(@filtering.searched(UrlInspection.all))
            @crawl_delays = CrawlDelays.new
            @index_delays = CrawlDelays.new(:first_indexed_at)
            @page_indexing = PageIndexing.new(params)
          end
          format.csv do
            send_csv UrlInspection.to_csv(inspections),
                     filename: "url-inspections-#{Date.current.iso8601}.csv"
          end
        end
      end

      def show
        @url_inspection = UrlInspection.find(params[:id])
      end

      # A batch rather than a range of days, since Google allows only so many
      # inspections a day.
      def sync
        SyncRequest.enqueue("url_inspections", limit: UrlInspectionSyncService::DEFAULT_LIMIT)
        redirect_to google_search_console_url_inspections_path,
                    notice: "Inspecting the next #{UrlInspectionSyncService::DEFAULT_LIMIT} pages in the background: requested ones and new entries first, then never-inspected ones. " \
                            "Refresh in a moment to see the new verdicts."
      end
    end
  end
end
