# encoding: UTF-8

require "csv"

class PageLike
  include Mongoid::Document
  include ReadOnly
  include DatedByDay

  CSV_HEADERS = ["URL", "Likes", "Countries", "First liked", "Last liked"].freeze

  field :slug, type: String
  field :url, type: String
  # camelCase because these are the frontend's own keys in the shared live database.
  field :likeCount, type: Integer, default: 0, as: :like_count
  field :countriesByDay, type: Hash, default: {}, as: :countries_by_day
  field :createdAt, type: Time, as: :created_at
  field :updatedAt, type: Time, as: :updated_at

  # Summed from the dated breakdown so the frontend only stores each like once.
  def likes_by_day
    countries_by_day.transform_values do |counts|
      counts.sum { |_, count| count.to_i }
    end
  end

  # Summed across days for the same reason as likes_by_day.
  def countries
    countries_by_day.each_value.with_object(Hash.new(0)) do |day, totals|
      CountryCodes.tally(day).each { |code, count| totals[code] += count }
    end
  end

  def likes_within(period)
    countries_within(period).values.sum
  end

  # ISO days sort as dates, so the period is compared as strings.
  def countries_within(period)
    countries_by_day.each_with_object(Hash.new(0)) do |(day, counts), totals|
      CountryCodes.tally(counts).each { |code, count| totals[code] += count } if period.covers_day?(day)
    end
  end

  class << self
    # Likes were only dated from some day, so a period reaching back before
    # it shows none rather than few.
    def first_day
      first_day_in(%w[countriesByDay])
    end

    def to_csv(page_likes = order(like_count: :desc), period: nil)
      CSV.generate do |csv|
        csv << CSV_HEADERS
        page_likes.each do |page_like|
          countries = if period
            page_like.countries_within(period)
          else
            page_like.countries
          end
          csv << [
            page_like.url,
            period ? page_like.likes_within(period) : page_like.like_count,
            countries.sort_by { |_, count| -count }.map do |code, count|
              "#{code}: #{count}"
            end.join("; ").presence,
            page_like.created_at&.utc&.iso8601(3),
            page_like.updated_at&.utc&.iso8601(3)
          ]
        end
      end
    end
  end
end
