# encoding: UTF-8

module Bing
  # When each list Bing gives only as it stands was last read. An empty answer
  # leaves no rows, so without this a list Bing has cleared would keep showing
  # the last day it had any.
  class SnapshotCheck
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_snapshot_checks"

    field :_id, type: String, overwrite: true
    field :date, type: Date
    # Marks the rows of the last read, as a day's copy also keeps those of
    # earlier ones.
    field :read_at, type: Time
  end
end
