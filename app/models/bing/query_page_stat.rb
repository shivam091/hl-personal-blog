# encoding: UTF-8

module Bing
  # Bing's page and query reports each give their side alone, so which pages
  # a query brought up, and the reverse, needs a report of its own. Bing
  # refreshes these once a week, so its dates are kept as given.
  class QueryPageStat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_query_page_stats"

    field :query, type: String
    field :page, type: String
    # The blog names pages by path, so this is what the two sources join on.
    field :page_path, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0
    field :position, type: Float
    field :click_position, type: Float

    key_fields :query, :page

    index({date: 1, query: 1, page: 1}, {unique: true})
    index({query: 1, date: 1})
    index({page_path: 1, date: 1})

    validates :query, :page, presence: true

    class << self
      # Summed as the page and query reports are, so a figure means the same
      # on every tab.
      def grouped(criteria, by:)
        GroupedScope.new(
          criteria,
          keys: by,
          sums: Stat::GROUP_SUMS,
          derived: Stat::GROUP_DERIVED,
          row_class: Google::SearchConsole::Performance::Total
        )
      end
    end
  end
end
