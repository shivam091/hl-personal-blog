# encoding: UTF-8

module Bing
  # Bing gives only today's link counts, so a copy is kept per day to show
  # them grow.
  class LinkCount
    include Mongoid::Document
    include DailySnapshot

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_link_counts"

    field :url, type: String
    field :count, type: Integer, default: 0

    key_fields :url

    index({date: 1, url: 1}, {unique: true})

    validates :url, presence: true
  end
end
