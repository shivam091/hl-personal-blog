# encoding: UTF-8

require "csv"

class PageView
  include Mongoid::Document
  include ReadOnly
  include DatedByDay

  CSV_HEADERS = ["URL", "Views", "Unique visitors", "Bot views", "Countries", "Created", "Last updated"].freeze
  # Unique visitors aren't counted by day, so a span has none.
  PERIOD_CSV_HEADERS = ["URL", "Views", "Bot views", "Countries", "Created", "Last updated"].freeze
  # Below this many hits, a page's bot share is mostly noise.
  MIN_HITS_FOR_BOT_SHARE = 20

  field :slug, type: String
  field :url, type: String
  # Undated, so they're kept apart from countriesByDay and added to it.
  field :countries, type: Hash, default: {}, as: :legacy_countries
  # Undated, so they're kept apart from devicesByDay and referrersByDay.
  field :devices, type: Hash, default: {}, as: :legacy_devices
  field :referrers, type: Hash, default: {}, as: :legacy_referrers
  # camelCase because these are the frontend's own keys in the shared live database.
  field :viewsByDay, type: Hash, default: {}, as: :legacy_views_by_day
  field :countriesByDay, type: Hash, default: {}, as: :countries_by_day
  field :devicesByDay, type: Hash, default: {}, as: :devices_by_day
  field :referrersByDay, type: Hash, default: {}, as: :referrers_by_day
  field :uniqueVisitorCount, type: Integer, default: 0, as: :unique_visitor_count
  field :visitorCount, type: Integer, default: 0, as: :visitor_count
  field :botsByDay, type: Hash, default: {}, as: :bots_by_day
  field :createdAt, type: Time, as: :created_at
  field :updatedAt, type: Time, as: :updated_at

  def countries
    CountryCodes.tally(all_time(legacy_countries, countries_by_day))
  end

  def devices
    all_time(legacy_devices, devices_by_day)
  end

  def referrers
    all_time(legacy_referrers, referrers_by_day)
  end

  def views_within(period)
    views_by_day.sum { |day, count| period.covers_day?(day) ? count : 0 }
  end

  def bot_count
    bots_by_day.sum { |_, count| count.to_i }
  end

  # Only from the day bots were dated, so a span reaching back before it reads low.
  def bots_within(period)
    bots_by_day.sum { |day, count| period.covers_day?(day) ? count.to_i : 0 }
  end

  # Days from before countries were dated count as Unknown, so the countries add up
  # to the span's views.
  def countries_within(period)
    CountryCodes.tally(within(
      legacy_views_by_day.transform_values do |count|
        {BlogStats::UNKNOWN_COUNTRY => count}
      end,
      period
    )
      .merge(within(countries_by_day, period)) do |_, legacy, dated|
        legacy + dated
      end)
  end

  def devices_within(period)
    within(devices_by_day, period)
  end

  def referrers_within(period)
    within(referrers_by_day, period)
  end

  # The deploy day can appear in both the legacy totals and the dated
  # breakdown, holding the counts from either side of the switch, so the two
  # are added rather than one replacing the other.
  def views_by_day
    countries_by_day.each_with_object(legacy_views_by_day.transform_values(&:to_i)) do |(day, counts), totals|
      totals[day] = totals.fetch(day, 0) + counts.sum { |_, count| count.to_i }
    end
  end

  class << self
    # A link to a page without views would open on not found.
    def paths_with_views(urls)
      where(:_id.in => urls.filter_map { |url| IndexCoverage.path_of(url) }).pluck(:_id).to_set
    end

    # Every page would otherwise be loaded just to add up two numbers.
    def hit_totals
      days = {
        "$map" => {
          "input" => {"$objectToArray" => {"$ifNull" => ["$botsByDay", {}]}},
          "in" => "$$this.v"
        }
      }
      row = collection.aggregate([
        {
          "$group" => {
            "_id" => nil,
            "bots" => {"$sum" => {"$sum" => days}},
            "humans" => {"$sum" => "$visitorCount"}
          }
        }
      ]).first || {}
      {bots: row["bots"].to_i, humans: row["humans"].to_i}
    end

    # A page bots favour is the one whose view count most needs the bots kept out.
    def bot_shares(limit: 15)
      only(:slug, :botsByDay, :visitorCount).filter_map do |page_view|
        bots = page_view.bot_count
        hits = bots + page_view.visitor_count
        [page_view.slug, bots, page_view.visitor_count, bots.fdiv(hits)] if hits >= MIN_HITS_FOR_BOT_SHARE
      end.sort_by { |slug, bots, _, share| [-share, -bots, slug] }.first(limit)
    end

    # Days before bots were dated are absent, which is not the same as a day no bot came.
    def bots_daily(period)
      only(:botsByDay).each_with_object(Hash.new(0)) do |page_view, days|
        page_view.bots_by_day.each do |day, count|
          days[day] += count.to_i if period.covers_day?(day)
        end
      end
    end

    def bots_first_day
      first_day_in(%w[botsByDay])
    end

    def to_csv(page_views = order(visitor_count: :desc), period: nil)
      CSV.generate do |csv|
        csv << (period ? PERIOD_CSV_HEADERS : CSV_HEADERS)
        page_views.each do |page_view|
          countries = if period
            page_view.countries_within(period)
          else
            page_view.countries
          end
          csv << [
            page_view.url, *(period ? [page_view.views_within(period), page_view.bots_within(period)] : [page_view.visitor_count, page_view.unique_visitor_count, page_view.bot_count]),
            countries.sort_by { |_, count| -count }.map do |code, count|
              "#{code}: #{count}"
            end.join("; ").presence,
            page_view.created_at&.utc&.iso8601(3), page_view.updated_at&.utc&.iso8601(3)
          ]
        end
      end
    end
  end

  private

  def all_time(legacy, by_day)
    by_day.each_value.with_object(legacy.transform_values(&:to_i)) do |day, totals|
      day.each { |key, count| totals[key] = totals.fetch(key, 0) + count.to_i }
    end
  end

  # ISO days sort as dates, so the period is compared as strings.
  def within(by_day, period)
    by_day.each_with_object(Hash.new(0)) do |(day, counts), totals|
      counts.each { |key, count| totals[key] += count.to_i } if period.covers_day?(day)
    end
  end
end
