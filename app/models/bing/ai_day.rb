# encoding: UTF-8

require "csv"

module Bing
  # A day at a time, as the daily export gives it, so any period's
  # citations can be added up from it.
  class AiDay
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_ai_days"

    field :citations, type: Integer, default: 0
    # Nil when the export had no such column, rather than read as none.
    field :cited_pages, type: Integer

    key_fields

    index({date: 1}, {unique: true})
  end
end
