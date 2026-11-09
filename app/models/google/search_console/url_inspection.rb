# encoding: UTF-8

require "csv"

module Google
  module SearchConsole
    class UrlInspection
      include Mongoid::Document

      # Apart from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google
      include Mongoid::Timestamps

      belongs_to :sitemap_page

      field :inspected_at, type: Time
      field :verdict, type: String
      field :coverage_state, type: String
      field :robots_txt_state, type: String
      field :indexing_state, type: String
      field :page_fetch_state, type: String
      field :crawled_as, type: String
      field :last_crawled_at, type: Time
      # Kept apart from the last crawl, which Google moves on every recrawl,
      # so how long a new entry waited for its first is still known later.
      field :first_crawled_at, type: Time
      # Kept apart from the verdict, which each inspection overwrites, so when
      # a page got in is still known after it drops out and comes back.
      field :first_indexed_at, type: Time
      # Google doesn't say when it indexed a page, only what a check found,
      # so this is the latest the page is known not to have been.
      field :indexed_after, type: Time
      # Apart from first_indexed_at, which never moves, so a page's return
      # after dropping out can be dated too.
      field :reindexed_at, type: Time
      field :google_canonical, type: String
      field :user_canonical, type: String
      field :sitemaps, type: Array, default: []
      field :referring_urls, type: Array, default: []
      field :rich_results_verdict, type: String
      field :rich_results, type: Array, default: []
      field :inspection_link, type: String

      index({sitemap_page_id: 1}, {unique: true})
      # Sorts carry an _id tiebreaker, which an index without it can't serve;
      # read backwards it also serves the oldest-first inspection queue.
      index({inspected_at: -1, _id: 1})
      index({verdict: 1})

      INDEXED = "PASS"

      scope :indexed, -> { where(verdict: INDEXED) }

      def indexed?
        verdict == INDEXED
      end

      # Google indexing another URL in this page's place is a common, quiet
      # reason a page gets no search traffic.
      def canonical_mismatch?
        google_canonical.present? &&
          user_canonical.present? &&
          google_canonical != user_canonical
      end

      def to_s
        sitemap_page&.url || "Removed page"
      end

      CoverageCount = Struct.new(:coverage_state, :count, keyword_init: true)

      class << self
        # By id, since the pages are in the blog's database and MongoDB can't
        # join across databases. A page never inspected isn't known to be
        # indexed. Pages gone from the sitemap are left out, as they're no
        # longer inspected and would keep their last verdict for good.
        def indexed_pages
          SitemapPage.in_sitemap.in(_id: indexed.distinct(:sitemap_page_id))
        end

        def not_indexed_pages
          SitemapPage.in_sitemap.not_in(_id: indexed.distinct(:sitemap_page_id))
        end

        def coverage_counts(scope)
          scope.collection.aggregate([
            {"$match" => scope.selector},
            {"$group" => {"_id" => "$coverage_state", "count" => {"$sum" => 1}}}
          ]).map do |row|
            CoverageCount.new(
              coverage_state: row["_id"].presence || "Unknown",
              count: row["count"]
            )
          end.sort_by { |row| [-row.count, row.coverage_state] }
        end

        def to_csv(inspections)
          CSV.generate do |csv|
            csv << ["URL", "Verdict", "Coverage", "Indexing", "Robots.txt", "Page fetch", "Crawled as", "Last crawled",
              "Indexed after", "First indexed", "Reindexed", "Google canonical", "Declared canonical", "Rich results", "Inspected", "Search Console link"]
            inspections.each do |inspection|
              csv << [inspection.to_s, inspection.verdict, inspection.coverage_state, inspection.indexing_state,
                inspection.robots_txt_state, inspection.page_fetch_state, inspection.crawled_as, inspection.last_crawled_at&.utc&.iso8601,
                inspection.indexed_after&.utc&.iso8601, inspection.first_indexed_at&.utc&.iso8601, inspection.reindexed_at&.utc&.iso8601,
                inspection.google_canonical, inspection.user_canonical, inspection.rich_results_verdict,
                inspection.inspected_at&.utc&.iso8601, inspection.inspection_link]
            end
          end
        end
      end
    end
  end
end
