# encoding: UTF-8

module Yandex
  # Old addresses and mistyped links aren't in the sitemap, so their failed
  # crawls would show up nowhere else.
  class CrawlProblem
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_crawl_problems"

    # As good as a 200, since the page only hasn't changed since the last crawl.
    NOT_MODIFIED = 304

    field :url, type: String
    # Not required, since Yandex doesn't always get a usable answer.
    field :http_status, type: Integer
    field :crawled_at, type: Time

    index({url: 1}, {unique: true})
    index({http_status: -1, crawled_at: -1})

    class << self
      def problem?(http_status)
        !(200..299).cover?(http_status) && http_status != NOT_MODIFIED
      end

      # One crawled fine since stays on record, but nothing is wrong with it
      # now.
      def unmended
        where(http_status: {
          "$not" => {"$gte" => 200, "$lte" => 299},
          "$ne" => NOT_MODIFIED
        })
      end

      # Redirects are often meant, so they matter less than errors.
      def worst_first
        unmended.order(http_status: :desc, crawled_at: :desc, url: :asc)
      end
    end
  end
end
