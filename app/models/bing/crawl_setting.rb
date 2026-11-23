# encoding: UTF-8

module Bing
  # Bing gives only the crawl setting as it is now, so a copy is kept per day
  # to see when it changed.
  class CrawlSetting
    include Mongoid::Document
    include DailySnapshot

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_crawl_settings"

    # Webmaster Tools sets the rate per hour, so one figure would hide the
    # hours crawling is slowed.
    field :crawl_rate, type: Array, default: []
    field :crawl_boost_available, type: Boolean
    field :crawl_boost_enabled, type: Boolean

    key_fields

    index({date: 1}, {unique: true})
  end
end
