# encoding: UTF-8

module Yandex
  # How the site stood with Yandex day by day. Its histories don't all cover
  # the same days, so a figure Yandex gave none of that day stays empty.
  class HealthDay
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_health_days"

    CODES = {
      code_2xx: "2xx (OK)",
      code_3xx: "3xx (redirect)",
      code_4xx: "4xx (client error)",
      code_5xx: "5xx (server error)",
      other_codes: "No usable answer"
    }.freeze
    LABELS = {
      in_search: "Pages in search",
      excluded_pages: "Excluded pages",
      appeared: "Came into search",
      removed: "Left search",
      quality_index: "Site quality index",
      external_links: "External links",
      broken_links: "Broken internal links",
      **CODES.transform_values { |label| "Crawled: #{label}" }
    }.transform_keys(&:to_s).freeze

    field :in_search, type: Integer
    # Yandex keeps no history of this one, so there's only a day per sync.
    field :excluded_pages, type: Integer
    field :appeared, type: Integer
    field :removed, type: Integer
    field :code_2xx, type: Integer
    field :code_3xx, type: Integer
    field :code_4xx, type: Integer
    field :code_5xx, type: Integer
    field :other_codes, type: Integer
    field :quality_index, type: Integer
    field :external_links, type: Integer
    field :broken_links, type: Integer

    key_fields

    index({date: 1}, {unique: true})

    class << self
      # So the export's headings match the page's.
      def human_attribute_name(attribute, options = {})
        LABELS.fetch(attribute.to_s) { super }
      end
    end

    def crawled
      codes = CODES.keys.filter_map { |field| self[field] }
      codes.sum if codes.any?
    end
  end
end
