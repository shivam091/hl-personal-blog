# encoding: UTF-8

module Bing
  # While the blog barely ranks, its own figures can't say whether a query is
  # worth writing for, so how often all of Bing searches it is kept instead.
  class KeywordStat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_keyword_stats"

    field :query, type: String
    field :country, type: String
    field :language, type: String
    # Both kept, since a phrase few search exactly can still sit inside many
    # longer searches.
    field :impressions, type: Integer, default: 0
    field :broad_impressions, type: Integer, default: 0

    key_fields :query, :country, :language

    index({date: 1, query: 1, country: 1, language: 1}, {unique: true})
    index({query: 1, date: 1})

    validates :query, presence: true

    Summary = Struct.new(
      :query,
      :week,
      :impressions,
      :broad_impressions,
      :average,
      :weeks,
      keyword_init: true
    )

    class << self
      # The latest week beside the average of all Bing keeps, since one week
      # alone can be a spike.
      def latest_weeks
        only(:query, :date, :impressions, :broad_impressions).to_a.group_by(&:query).map do |query, weeks|
          latest = weeks.max_by(&:date)
          Summary.new(
            query: query,
            week: latest.date,
            impressions: latest.impressions,
            broad_impressions: latest.broad_impressions,
            average: weeks.sum(&:impressions).fdiv(weeks.size),
            weeks: weeks.size
          )
        end.sort_by { |summary| [-summary.average, summary.query] }
      end
    end
  end
end
