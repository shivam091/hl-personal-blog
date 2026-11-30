# encoding: UTF-8

module Yandex
  # Links to the blog from other sites, of which Yandex gives only examples.
  class Backlink
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_backlinks"

    field :source_url, type: String
    field :destination_url, type: String
    field :discovered_on, type: Date
    field :last_crawled_on, type: Date

    index({source_url: 1, destination_url: 1}, {unique: true})
    index({discovered_on: -1})
  end
end
