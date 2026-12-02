# encoding: UTF-8

module Seznam
  # Kept here because Seznam only gives about the last month.
  class IndexDay
    include Mongoid::Document
    include DailyStat

    # In the blog's own database, unlike the other engines' copies, since a
    # row a day and one a page are too few to crowd it.
    store_in collection: "seznam_index_days"

    LABELS = {indexed: "Pages in the index", downloaded: "Pages downloaded", redirected: "Redirects", failed: "Pages with errors"}.transform_keys(&:to_s).freeze

    field :indexed, type: Integer
    field :downloaded, type: Integer
    field :redirected, type: Integer
    field :failed, type: Integer

    key_fields

    index({date: 1}, {unique: true})

    class << self
      # So the export's headings match the page's.
      def human_attribute_name(attribute, options = {})
        LABELS.fetch(attribute.to_s) { super }
      end
    end
  end
end
