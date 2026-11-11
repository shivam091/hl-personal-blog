# encoding: UTF-8

module Google
  module SearchConsole
    # Kept per search type, since each is its own report in Search Console
    # and Google doesn't say whether their figures overlap.
    class GenerativeAiStat
      include Mongoid::Document

      # Apart from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google

      include DailyStat

      field :search_type, type: String
      field :impressions, type: Integer, default: 0
      # None for a day last uploaded from an export made before Google
      # counted clicks, so it isn't read as a day no one clicked.
      field :clicks, type: Integer

      key_fields :search_type

      index({search_type: 1, date: 1}, {unique: true})

      validates :search_type, presence: true
      validates :impressions, numericality: {
        only_integer: true,
        greater_than_or_equal_to: 0
      }
      validates :clicks, numericality: {
        only_integer: true,
        greater_than_or_equal_to: 0
      }, allow_nil: true

      # The type every other report reads, and the page opens on, however
      # many days another type has uploaded, so starting on multimodal
      # doesn't change what they show.
      PRIMARY_SEARCH_TYPE = "Web (text-based)"
      # So a file whose figures match another type's day for day, such as a
      # text-based export picked as multimodal, isn't kept twice. Short ones
      # can match by chance.
      MIN_MATCHING_DAYS = 7

      class << self
        # Raises on a failing day, so the breakdowns never stand beside days
        # that didn't go in.
        def record(workbook)
          days = workbook.daily.map do |date, (impressions, clicks)|
            {
              date: date,
              search_type: workbook.search_type,
              impressions: impressions,
              clicks: clicks
            }
          end
          result = sync(days, scope: where(search_type: workbook.search_type))
          raise GenerativeAiWorkbook::Error, "Some days couldn't be saved: #{result.errors.to_sentence}" if result.errors.any?

          result
        end

        # Counted in one pass rather than a query a type, since every report
        # page that shows AI impressions asks.
        def search_types
          collection.aggregate([
            {"$group" => {"_id" => "$search_type", "days" => {"$sum" => 1}}}
          ])
            .map { |row| [row["_id"], row["days"]] }
            .sort_by do |type, days|
              [type == PRIMARY_SEARCH_TYPE ? 0 : 1, -days, type]
            end
            .map(&:first)
        end

        # Read before anything is kept, so a mislabelled export changes
        # nothing.
        def duplicate_of(workbook)
          if workbook.daily.size < MIN_MATCHING_DAYS ||
            workbook.daily.values.sum(&:first).zero?
            return
          end

          where(:search_type.ne => workbook.search_type, :date.gte => workbook.from, :date.lte => workbook.to)
            .pluck(:search_type, :date, :impressions, :clicks)
            .group_by(&:first)
            .find do |_, days|
              stored = days.to_h do |_, date, impressions, clicks|
                [date.to_date, [impressions, clicks]]
              end
              workbook.daily.all? do |date, (impressions, clicks)|
                kept = stored[date]
                kept &&
                  kept.first == impressions &&
                  (clicks.nil? || kept.last.nil? || kept.last == clicks)
              end
            end&.first
        end
      end
    end
  end
end
