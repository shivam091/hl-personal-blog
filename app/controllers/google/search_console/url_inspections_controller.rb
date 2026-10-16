# encoding: UTF-8

module Google
  module SearchConsole
    class UrlInspectionsController < ApplicationController
      SEARCH_FIELDS = [
        Filtering::RelatedContains.new(:q, field: :crawled_page_id, label: "URL contains", model: CrawledPage, model_field: :url,
          placeholder: "e.g. /post/ or css-grid"),
        Filtering::Contains.new(:coverage, field: :coverage_state, label: "Coverage contains", placeholder: "e.g. Crawled or redirect"),
        Filtering::DateRange.new(:crawled, field: :last_crawled_at, label: "Last crawled"),
        Filtering::DateRange.new(:indexed, field: :first_indexed_at, label: "First indexed"),
        Filtering::DateRange.new(:inspected, field: :inspected_at, label: "Inspected"),
        Filtering::Condition.new(:issue, label: "Issue", conditions: {
          "canonical" => ["Google chose another canonical", {
            :google_canonical.nin => [nil, ""], :user_canonical.nin => [nil, ""],
            "$expr" => {"$ne" => ["$google_canonical", "$user_canonical"]}
          }],
          "rich_results" => ["Rich result issues", {:rich_results_verdict.in => %w[FAIL PARTIAL]}],
          "no_rich_results" => ["No rich results detected", {"rich_results.0" => {"$exists" => false}}],
          "no_sitemap" => ["Not in a sitemap", {"sitemaps.0" => {"$exists" => false}}]
        })
      ].freeze
      VERDICT_TABS = Filtering::Tabs.new(:verdict, field: :verdict, label: "Filter by verdict",
        choices: {"pass" => ["Indexed", "PASS"], "neutral" => ["Excluded", "NEUTRAL"], "fail" => ["Error", "FAIL"], "partial" => ["Partial", "PARTIAL"]})
      UNINSPECTED_SHOWN = 10
      IMAGES_SHOWN = 10
      SORT_COLUMNS = {
        "inspected_at" => "desc", "last_crawled_at" => "desc", "first_indexed_at" => "desc", "verdict" => "asc", "coverage_state" => "asc"
      }.freeze

      def index
        @filtering = Filtering.new(params, fields: SEARCH_FIELDS, tabs: VERDICT_TABS)
        @sorting = Sorting.new(params, columns: SORT_COLUMNS, tiebreaker: :_id)
        inspections = @sorting.apply(@filtering.apply(UrlInspection.all)).includes(:crawled_page)

        respond_to do |format|
          format.html do
            @pagination = Pagination.new(inspections, params)
            @url_inspections = @pagination.records
            @tab_counts = @filtering.tab_counts(UrlInspection.all)
            # Newest change first, since a page just published or edited is the
            # one likeliest to be waited on.
            uninspected = CrawledPage.not_in(_id: UrlInspection.distinct(:crawled_page_id))
            @uninspected_count = uninspected.count
            @uninspected = uninspected.order(last_modified_at: :desc).limit(UNINSPECTED_SHOWN).to_a
            @new_entries = NewEntries.new.not_indexed
            # Searched but not narrowed to a verdict, so excluded pages can be
            # compared with indexed ones.
            @coverage_counts = UrlInspection.coverage_counts(@filtering.searched(UrlInspection.all))
            @crawl_delays = CrawlDelays.new
            @index_delays = CrawlDelays.new(:first_indexed_at)
            @page_indexing = PageIndexing.new(params)
            load_images
          end
          format.csv do
            send_csv UrlInspection.to_csv(inspections), filename: "url-inspections-#{Date.current.iso8601}.csv"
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
          notice: "Inspecting the next #{UrlInspectionSyncService::DEFAULT_LIMIT} pages in the background, never-inspected ones first. " \
            "Refresh in a moment to see the new verdicts."
      end

      private

      # Not-indexed ones listed, since those are the ones to act on.
      def load_images
        @image_count = CrawledImage.count
        @image_verdicts = ImageInspection.collection.aggregate([{"$group" => {"_id" => "$verdict", "count" => {"$sum" => 1}}}])
          .to_h { |row| [row["_id"], row["count"]] }
        @images_not_indexed = ImageInspection.where(:verdict.ne => "PASS").order(inspected_at: :desc).limit(IMAGES_SHOWN)
          .includes(:crawled_image).to_a
      end
    end
  end
end
