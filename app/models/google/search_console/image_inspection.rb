# encoding: UTF-8

module Google
  module SearchConsole
    # Google's verdict on an image URL, apart from page inspections so their
    # coverage charts and indexing dates stay about pages.
    class ImageInspection
      include Mongoid::Document

      # Away from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google
      include Mongoid::Timestamps

      belongs_to :crawled_image

      field :inspected_at, type: Time
      field :verdict, type: String
      field :coverage_state, type: String
      field :robots_txt_state, type: String
      field :indexing_state, type: String
      field :page_fetch_state, type: String
      field :last_crawled_at, type: Time
      field :inspection_link, type: String

      index({crawled_image_id: 1}, {unique: true})
      index({inspected_at: 1})

      def indexed?
        verdict == "PASS"
      end

      def to_s
        crawled_image&.url || "Removed image"
      end
    end
  end
end
