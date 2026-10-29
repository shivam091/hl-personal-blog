# encoding: UTF-8

class PageLikeSeen
  include Mongoid::Document

  # The frontend's name for it, which Mongoid's pluralised default wouldn't
  # find.
  store_in collection: "page_like_seen"

  field :slug, type: String
  # camelCase because these are the frontend's own keys in the shared live database.
  field :ipHash, type: String, as: :ip_hash
  field :country, type: String
  field :at, type: Time, as: :seen_at

  validates :slug, :ip_hash, presence: true

  class << self
    # Over all the pages at once, since a page takes one like a person and
    # its likers alone would only repeat its likes.
    def likers_of(slugs, period = nil)
      markers = where(:slug.in => slugs)
      (period ? period.apply_times(markers, :seen_at) : markers).distinct(:ip_hash).size
    end
  end
end
