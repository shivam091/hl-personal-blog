# encoding: UTF-8

module Google
  module SearchConsole
    # A request to index a page, made by hand in Search Console since Google
    # offers no API for it. Kept until an inspection finds the page indexed,
    # so the page is inspected first each day until then.
    class IndexRequest
      include Mongoid::Document

      # Apart from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google

      belongs_to :sitemap_page

      field :requested_at, type: Time

      index({sitemap_page_id: 1}, {unique: true})
      index({requested_at: 1})

      validates :requested_at, presence: true
    end
  end
end
