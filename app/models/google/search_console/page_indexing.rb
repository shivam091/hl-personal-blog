# encoding: UTF-8

module Google
  module SearchConsole
    # Search Console's Page indexing report, rebuilt from URL inspections,
    # since its API doesn't offer one. Past verdicts aren't kept, so only where
    # each page stands now can be shown, not how that changed.
    class PageIndexing
      PAGES = {
        "all" => "All known pages",
        "submitted" => "All submitted pages",
        "unsubmitted" => "Unsubmitted pages only"
      }.freeze

      Reason = Struct.new(:coverage_state, :count, keyword_init: true)

      attr_reader :pages

      def initialize(params = {})
        @pages = params[:indexing_pages].presence_in([*PAGES.keys, *sitemaps]) ||
                   "all"
      end

      # Every sitemap Google says a page was found in, with the ones Search
      # Console lists, so a sitemap no inspected page is in yet still shows.
      def sitemaps
        @sitemaps ||= (UrlInspection.distinct(:sitemaps) | Sitemap.distinct(:path)).compact_blank.sort
      end

      def indexed
        inspections.count(&:indexed?)
      end

      def not_indexed
        inspections.size - indexed
      end

      def any?
        inspections.any?
      end

      def reasons
        inspections.reject(&:indexed?).map do |inspection|
          inspection.coverage_state.presence || "Unknown"
        end.tally
          .map do |state, count|
            Reason.new(coverage_state: state, count: count)
          end.sort_by { |row| [-row.count, row.coverage_state] }
      end

      private

      # Sitemaps are as of the latest inspection, as Google keeps no record of
      # them over time either.
      def inspections
        @inspections ||= begin
          scope = UrlInspection.only(:verdict, :coverage_state, :sitemaps)
          scope = case pages
          when "all" then scope
          when "submitted" then scope.where("sitemaps.0" => {"$exists" => true})
          when "unsubmitted" then scope.where("sitemaps.0" => {"$exists" => false})
          else scope.where(sitemaps: pages)
          end
          scope.to_a
        end
      end
    end
  end
end
