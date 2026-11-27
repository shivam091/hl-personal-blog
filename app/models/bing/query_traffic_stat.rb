# encoding: UTF-8

module Bing
  # The query report is refreshed weekly, while Bing refreshes a top query's
  # own figures daily.
  class QueryTrafficStat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_query_traffic_stats"

    field :query, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0

    key_fields :query

    index({date: 1, query: 1}, {unique: true})
    index({query: 1, date: 1})

    validates :query, presence: true

    Total = Struct.new(:query, :clicks, :impressions, :from, :to, keyword_init: true)

    class << self
      def grouped_totals
        only(:query, :date, :clicks, :impressions).to_a.group_by(&:query).map do |query, days|
          dates = days.map(&:date)
          Total.new(query: query, clicks: days.sum(&:clicks), impressions: days.sum(&:impressions), from: dates.min, to: dates.max)
        end.sort_by { |total| [-total.impressions, -total.clicks, total.query] }
      end
    end
  end
end
