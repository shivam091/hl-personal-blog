# encoding: UTF-8

module Bing
  # Bing's API counts a day's crawl errors without naming the pages, so the
  # blog's own record of what Bingbot was refused is the only way to find them.
  class CrawlFailure
    include Mongoid::Document
    include ReadOnly

    # Apart from the blog's live database, so a run of failures can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_crawl_failures"

    # Bing dates its figures by Pacific days, so a day in any other zone
    # would list some of its neighbour's failures.
    ZONE = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]

    field :url, type: String
    field :status, type: Integer
    field :referrer, type: String
    field :at, type: Time

    class << self
      def on(date)
        where(:at.gte => date.in_time_zone(ZONE), :at.lt => (date + 1).in_time_zone(ZONE))
      end

      def day_counts
        pluck(:at).map { |at| at.in_time_zone(ZONE).to_date }.tally
      end

      # A day before recording began would otherwise pass for one without
      # failures.
      def first_day
        order(at: :asc).pick(:at)&.in_time_zone(ZONE)&.to_date
      end
    end
  end
end
