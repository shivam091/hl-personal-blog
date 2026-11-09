# encoding: UTF-8

require "csv"

module Google
  module SearchConsole
    # How the blog's covers do in Google Images, read through the page each is
    # shown on: URL inspection only knows web pages and calls every image
    # unknown, and Search Console counts image results by page, not by file.
    class ImageSearch
      Row = Struct.new(
        :image,
        :page_path,
        :inspection,
        :impressions,
        :clicks,
        :position,
        :impressions_before,
        :clicks_before,
        keyword_init: true
      ) do
        def image_path
          IndexCoverage.path_of(image.url) || image.url
        end

        def shown?
          impressions.positive?
        end

        # A page not inspected yet isn't known to be missing.
        def page_not_indexed?
          inspection.present? && !inspection.indexed?
        end

        def matches?(text)
          [image.url, image.page_url].compact.any? do |url|
            url.downcase.include?(text.downcase)
          end
        end
      end

      CSV_HEADERS = [
        "Image",
        "Page",
        "Image search impressions",
        "Image search clicks",
        "Position",
        "Page verdict",
        "Page coverage",
        "Page last crawled",
        "Page inspected"
      ].freeze

      def initialize(period)
        @period = period
      end

      def rows
        @rows ||= images.map { |image| row_for(image) }
      end

      # Only with the period before synced, so a first sync doesn't read as a
      # jump from zero.
      def compared?
        return @compared if defined?(@compared)

        @compared = @period.compare? && Summary.new(@period).previous_synced?
      end

      class << self
        # Each page once, since the covers of a page with several share its
        # figures.
        def totals(rows, *fields)
          by_page = rows.uniq(&:page_path)
          fields.map do |field|
            by_page.sum { |row| row.public_send(field).to_i }
          end
        end

        def to_csv(rows)
          CSV.generate do |csv|
            csv << CSV_HEADERS
            rows.each do |row|
              inspection = row.inspection
              csv << [row.image.url, row.image.page_url, row.impressions, row.clicks, row.position&.round(1), inspection&.verdict,
                inspection&.coverage_state, inspection&.last_crawled_at&.utc&.iso8601, inspection&.inspected_at&.utc&.iso8601]
            end
          end
        end
      end

      private

      def images
        @images ||= SitemapImage.all.to_a
      end

      def row_for(image)
        path = IndexCoverage.path_of(image.page_url) if image.page_url.present?
        found = figures[path]
        before = figures_before[path] if compared?
        Row.new(
          image: image,
          page_path: path,
          inspection: inspections[image.page_url],
          impressions: found&.impressions.to_i,
          clicks: found&.clicks.to_i,
          position: found&.position,
          impressions_before: (before&.impressions.to_i if compared?),
          clicks_before: (before&.clicks.to_i if compared?)
        )
      end

      def inspections
        @inspections ||= SitemapPage.where(:url.in => images.filter_map(&:page_url).uniq).includes(:url_inspection)
          .to_h { |page| [page.url, page.url_inspection] }
      end

      def figures
        @figures ||= by_page(@period)
      end

      def figures_before
        @figures_before ||= by_page(@period.previous)
      end

      def by_page(within)
        Stat.grouped(within.apply(Stat.page_totals.where(search_type: "image")), by: [:page_path]).index_by do |row|
          row[:page_path]
        end
      end
    end
  end
end
