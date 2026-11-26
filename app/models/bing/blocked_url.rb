# encoding: UTF-8

module Bing
  # A block hides a page from Bing's results as surely as a crawl error does,
  # and Bing lists only those blocked now, so a copy is kept per day.
  class BlockedUrl
    include Mongoid::Document
    include DailySnapshot

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_blocked_urls"

    # Bing sends bare numbers, which would say nothing on a page.
    ENTITY_TYPES = {0 => "page", 1 => "directory"}.freeze
    REQUEST_TYPES = {0 => "cache_only", 1 => "full_removal"}.freeze

    field :url, type: String
    field :entity_type, type: String
    field :request_type, type: String
    field :blocked_on, type: Date
    field :days_to_expire, type: Integer

    key_fields :url

    index({date: 1, url: 1}, {unique: true})

    validates :url, presence: true
  end
end
