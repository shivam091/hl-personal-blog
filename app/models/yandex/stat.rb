# encoding: UTF-8

module Yandex
  # Copied from Yandex Webmaster, which gives pages and queries for only the
  # last two weeks; older ones come from its extended exports (ExportedRow).
  # The reports share the collection: the site's daily totals, whole and by
  # device, and pages and queries, apart, paired, and pages by country.
  class Stat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_stats"

    REPORTS = %w[site device page query country query_page].freeze
    # Worked out as Bing's are, so the engines' averages compare.
    GROUP_SUMS = Bing::Stat::GROUP_SUMS.merge(demand: "$demand").freeze

    field :report, type: String
    field :page, type: String
    # The blog names pages by path, so this is what the two sources join on.
    field :page_path, type: String
    field :query, type: String
    field :device, type: String
    field :country, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0
    field :position, type: Float
    # Only the site's totals have it, whole and by device.
    field :click_position, type: Float
    # How often people searched for it on Yandex, whether or not the blog
    # was shown. The site's totals have none.
    field :demand, type: Integer
    # So figures added up from exports, which cover only some pages, never
    # replace a day the sync brought whole.
    field :exported, type: Boolean

    key_fields :report, :page, :query, :device, :country

    index({report: 1, date: 1})
    index({report: 1, page_path: 1, date: 1})
    index({report: 1, query: 1, date: 1})

    validates :report, inclusion: {in: REPORTS}

    scope :site_totals, -> { where(report: "site") }
    scope :pages, -> { where(report: "page") }
    scope :queries, -> { where(report: "query") }
    scope :devices, -> { where(report: "device") }
    scope :countries, -> { where(report: "country") }
    scope :query_pages, -> { where(report: "query_page") }
    # Days the sync brought, with every page and query in them.
    scope :whole, -> { where(:exported.ne => true) }

    class << self
      def grouped(criteria, by:)
        GroupedScope.new(criteria, keys: by, sums: GROUP_SUMS, derived: Bing::Stat::GROUP_DERIVED, row_class: Google::SearchConsole::Performance::Total)
      end
    end
  end
end
