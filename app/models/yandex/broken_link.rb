# encoding: UTF-8

module Yandex
  # Links within the blog that lead nowhere Yandex can use, of which it
  # gives only examples.
  class BrokenLink
    include Mongoid::Document
    include YandexListed

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_broken_links"

    REASONS = {
      "SITE_ERROR" => "The page answers with an error",
      "DISALLOWED_BY_USER" => "Missing, or kept from indexing",
      "UNSUPPORTED_BY_ROBOT" => "Not something Yandex's robot reads"
    }.freeze

    field :source_url, type: String
    field :destination_url, type: String
    field :reason, type: String
    field :discovered_on, type: Date
    field :last_crawled_on, type: Date

    index({source_url: 1, destination_url: 1, reason: 1}, {unique: true})
    index({discovered_on: -1})

    def reason_label
      REASONS.fetch(reason, reason)
    end
  end
end
