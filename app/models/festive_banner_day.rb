# encoding: UTF-8

# Counts per IST day rather than per reader, as the banner greets readers who
# declined analytics too, so a period's closes can be summed but never followed
# back to one reader.
class FestiveBannerDay
  include Mongoid::Document
  include ReadOnly

  # The frontend's name for it, which Mongoid's pluralised default wouldn't
  # find.
  store_in collection: "festive_banner_days"

  # A String to match how the frontend writes it, so reads don't mis-cast.
  field :day, type: String
  # By occasion id, then split three ways side by side (countries, devices,
  # themes) plus where closes happened (pages), rather than crossed, so a
  # day's document stays small.
  field :occasions, type: Hash, default: {}
  field :createdAt, type: Time, as: :created_at
  field :updatedAt, type: Time, as: :updated_at

  class << self
    # ISO days sort as dates, so the period is compared as strings.
    def within(period)
      period.apply_days(self, :day)
    end

    # Recording began on some day, so a period reaching back before it shows
    # none rather than few.
    def first_day
      Date.iso8601(order(day: :asc).only(:day).first&.day.to_s)
    rescue Date::Error
      nil
    end
  end
end
