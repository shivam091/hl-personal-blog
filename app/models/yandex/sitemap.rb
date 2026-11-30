# encoding: UTF-8

require "csv"

module Yandex
  class Sitemap
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_sitemaps"

    SOURCES = {"ROBOTS_TXT" => "robots.txt", "WEBMASTER" => "Webmaster", "INDEX_SITEMAP" => "Another sitemap"}.freeze

    field :url, type: String
    field :yandex_id, type: String
    field :sources, type: Array, default: []
    field :added_at, type: Time
    # Nil until Yandex's robot has read it.
    field :last_crawled_at, type: Time
    field :url_count, type: Integer
    field :error_count, type: Integer
    field :recrawl_requested_at, type: Time
    # Shared by the whole site, and kept on each sitemap to show beside it.
    field :recrawls_left, type: Integer
    field :recrawl_allowed_on, type: Date

    index({url: 1}, {unique: true})

    validates :url, presence: true

    scope :unread, -> { where(last_crawled_at: nil) }

    def to_s
      url
    end

    def source_labels
      sources.map { |source| SOURCES.fetch(source, source) }
    end

    # Only the blog's own sitemap, since its pages are the ones known here.
    def pages_changed
      return 0 unless last_crawled_at && url == Blog.sitemap_url

      SitemapPage.any_of({:last_modified_at.gt => last_crawled_at}, {:removed_from_sitemap_at.gt => last_crawled_at}).count
    end

    class << self
      def to_csv(sitemaps)
        CSV.generate do |csv|
          csv << ["URL", "Known from", "Added", "Last read", "URLs", "Errors", "Re-crawl asked for"]
          sitemaps.each do |sitemap|
            csv << [sitemap.url, sitemap.source_labels.join(", "), sitemap.added_at&.utc&.iso8601, sitemap.last_crawled_at&.utc&.iso8601,
              sitemap.url_count, sitemap.error_count, sitemap.recrawl_requested_at&.utc&.iso8601]
          end
        end
      end
    end
  end
end
