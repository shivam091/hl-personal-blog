# encoding: UTF-8

require "csv"

module Bing
  # Named as Bing calls them, since it takes RSS and Atom as well as
  # sitemaps.
  class Feed
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_feeds"

    field :url, type: String
    field :feed_type, type: String
    # Kept in Bing's own words, as it documents no list to read them against.
    field :status, type: String
    field :submitted_at, type: Time
    field :last_crawled_at, type: Time
    field :url_count, type: Integer, default: 0
    field :file_size, type: Integer, default: 0
    field :compressed, type: Boolean, default: false

    index({url: 1}, {unique: true})

    validates :url, presence: true

    def success?
      status.to_s.casecmp?("success")
    end

    def to_s
      url
    end

    class << self
      def to_csv(feeds)
        CSV.generate do |csv|
          csv << ["URL", "Type", "Status", "Submitted", "Last crawled", "URLs", "Size (bytes)", "Compressed"]
          feeds.each do |feed|
            csv << [feed.url, feed.feed_type, feed.status, feed.submitted_at&.utc&.iso8601, feed.last_crawled_at&.utc&.iso8601,
              feed.url_count, feed.file_size, feed.compressed ? "Yes" : "No"]
          end
        end
      end
    end
  end
end
