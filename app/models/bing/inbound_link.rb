# encoding: UTF-8

module Bing
  # Bing shows no history of links won or lost, so the links it knows of
  # today are kept per day.
  class InboundLink
    include Mongoid::Document
    include DailySnapshot

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_inbound_links"

    field :target_url, type: String
    field :source_url, type: String
    field :anchor_text, type: String

    # One page can link to the same page twice with different words.
    key_fields :target_url, :source_url, :anchor_text

    index({date: 1, target_url: 1, source_url: 1, anchor_text: 1})

    validates :target_url, :source_url, presence: true
  end
end
