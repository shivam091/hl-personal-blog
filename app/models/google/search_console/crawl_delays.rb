# encoding: UTF-8

module Google
  module SearchConsole
    # How long Google takes to first crawl, or to index, a new entry, so a
    # slowdown shows before it costs a post its first weeks of search traffic.
    class CrawlDelays
      include PublishingDelays

      def initialize(field = :first_crawled_at)
        @field = field
      end

      # Only entries first inspected while still new: an older page's first
      # inspection may come long after its first crawl, which Google no
      # longer reports.
      def days
        @days ||= begin
          published = FeedEntry.where(:published_at.ne => nil).only(:_id, :published_at).to_h do |entry|
            [entry.url, entry.published_at]
          end
          pages = SitemapPage.where(:url.in => published.keys).only(:_id, :url).index_by(&:id)
          UrlInspection.where(:sitemap_page_id.in => pages.keys, @field.ne => nil)
            .only(:sitemap_page_id, @field, :created_at).filter_map do |inspection|
              published_at = published[pages[inspection.sitemap_page_id].url]
              next if inspection.created_at > published_at + NewEntries::DAYS.days

              delay = (inspection[@field].to_date - published_at.to_date).to_i
              # A crawl before publishing was of the URL's earlier life.
              delay unless delay.negative?
            end
        end
      end
    end
  end
end
