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

    Total = Struct.new(
      :query,
      :clicks,
      :impressions,
      :from,
      :to,
      keyword_init: true
    )

    Days = Struct.new(:dates, :clicks, :impressions, keyword_init: true)

    class << self
      # Bing leaves out a day a query wasn't shown on, which reads as none
      # only where Bing had the site's own figures for that day by the last
      # sync of these; any other day stays unknown.
      def by_day(period, queries:)
        dates = (period.from..period.to).to_a
        latest = order(date: :desc).first&.date
        known = period.apply(Stat.site_totals).pluck(:date).to_set.select do |date|
          latest && date <= latest
        end
        stored = period.apply(all).where(:query.in => queries).index_by do |stat|
          [stat.query, stat.date]
        end
        figures = lambda do |field|
          queries.index_with do |query|
            dates.map do |date|
              stored[[query, date]]&.public_send(field) ||
                (0 if known.include?(date))
            end
          end
        end
        Days.new(
          dates: dates,
          clicks: figures.(:clicks),
          impressions: figures.(:impressions)
        )
      end

      def grouped_totals
        only(:query, :date, :clicks, :impressions).to_a.group_by(&:query).map do |query, days|
          dates = days.map(&:date)
          Total.new(
            query: query,
            clicks: days.sum(&:clicks),
            impressions: days.sum(&:impressions),
            from: dates.min,
            to: dates.max
          )
        end.sort_by { |total| [-total.impressions, -total.clicks, total.query] }
      end
    end
  end
end
