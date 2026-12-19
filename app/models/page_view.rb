# encoding: UTF-8

require "csv"

class PageView
  include Mongoid::Document
  include ReadOnly
  include DatedByDay

  CSV_HEADERS = ["URL", "Views", "Unique visitors", "Engaged views", "Bot views", "Countries", "Created", "Last updated"].freeze
  # Unique visitors aren't counted by day, so a span has none.
  PERIOD_CSV_HEADERS = ["URL", "Views", "Engaged views", "Bot views", "Countries", "Created", "Last updated"].freeze
  # Below this many hits, a page's bot share is mostly noise.
  MIN_HITS_FOR_BOT_SHARE = 20
  NO_CAMPAIGN_PART = "(none)"

  Campaign = Struct.new(:source, :medium, :name, :content, :term, :id)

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
  field :campaignsByDay, type: Hash, default: {}, as: :campaigns_by_day
  # Absent on pages counted before the frontend recorded consent, so it defaults to empty rather than to all unset.
  field :consentByDay, type: Hash, default: {}, as: :consent_by_day
  # Webdriver views are already left out as bots while datacentre ones stay in the human counts,
  # so datacentre traffic is tallied apart.
  field :suspectByDay, type: Hash, default: {}, as: :suspect_by_day
  field :uniqueVisitorCount, type: Integer, default: 0, as: :unique_visitor_count
  field :visitorCount, type: Integer, default: 0, as: :visitor_count
  field :botsByDay, type: Hash, default: {}, as: :bots_by_day
  # Older days were counted without names, so it can add up to less than botsByDay.
  field :botSourcesByDay, type: Hash, default: {}, as: :bot_sources_by_day
  # Bots in ordinary browsers pass every other check, so without this a rush of them reads as real traffic.
  field :engagementByDay, type: Hash, default: {}, as: :engagement_by_day
  # Days from before the steps were told apart would be lost without this.
  field :engagedByDay, type: Hash, default: {}, as: :engaged_by_day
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

  # A day the steps began on can hold both counts, from either side of the
  # switch, so the two are added.
  def engaged_views_by_day
    engagement_by_day.transform_values do |steps|
      steps[EngagedViews::ENGAGED_STEP].to_i
    end
      .merge(engaged_by_day.transform_values(&:to_i)) do |_, stepped, older|
        stepped + older
      end
  end

  def engaged_count
    engaged_views_by_day.values.sum
  end

  def engaged_within(period)
    engaged_views_by_day.sum do |day, count|
      period.covers_day?(day) ? count : 0
    end
  end

  # Only from the day bots were dated, so a span reaching back before it reads low.
  def bots_within(period)
    bots_by_day.sum { |day, count| period.covers_day?(day) ? count.to_i : 0 }
  end

  def bot_sources_within(period)
    within(bot_sources_by_day, period)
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

  def campaigns_within(period)
    within(campaigns_by_day, period)
  end

  # Cut to the period like the page's other breakdowns, so its consent split lines up with them.
  def consent_within(period)
    within(consent_by_day, period)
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
      daily_counts(:botsByDay, period)
    end

    def bots_first_day
      first_day_in(%w[botsByDay])
    end

    def bot_sources_first_day
      first_day_in(%w[botSourcesByDay])
    end

    # An older engaged view passed every step up to that one, so leaving it out
    # of them would put more views on a later step than on an earlier one.
    def engagement_daily(period)
      daily_totals(:engagementByDay, period).tap do |days|
        daily_counts(:engagedByDay, period).each do |day, count|
          EngagedViews::STEPS_TO_ENGAGED.each do |step|
            days[day][step] += count
          end
        end
      end
    end

    def engaged_by_page(period)
      only(:slug, :engagementByDay, :engagedByDay).to_h do |page_view|
        [page_view.slug, page_view.engaged_within(period)]
      end
    end

    def engaged_first_day
      first_day_in(%w[engagementByDay engagedByDay])
    end

    def engagement_first_day
      first_day_in(%w[engagementByDay])
    end

    # Days from before consent was recorded are absent, so they don't read as
    # days nobody was asked.
    def consent_daily(period)
      daily_totals(:consentByDay, period)
    end

    # Days from before automation signals were recorded are absent, so they
    # don't read as days without any.
    def suspect_daily(period)
      daily_totals(:suspectByDay, period)
    end

    def suspects_within(period)
      suspect_daily(period).each_value.with_object(Hash.new(0)) do |kinds, totals|
        kinds.each { |kind, count| totals[kind] += count }
      end
    end

    # Each field began on its own day, so the report keeps them apart to say which days it can trust.
    def suspect_first_day
      first_day_in(%w[suspectByDay])
    end

    # Views were only split by consent from some day, so a period reaching back
    # before it covers fewer views than it seems to.
    def consent_first_day
      first_day_in(%w[consentByDay])
    end

    def daily_counts(field, period)
      only(field).each_with_object(Hash.new(0)) do |page_view, days|
        page_view.public_send(field).each do |day, count|
          days[day] += count.to_i if period.covers_day?(day)
        end
      end
    end

    # One routine for every by-day tally, so consent and automation are cut to a
    # period the same way.
    def daily_totals(field, period)
      only(field).each_with_object(Hash.new do |hash, day|
        hash[day] = Hash.new(0)
      end) do |page_view, days|
        page_view.public_send(field).each do |day, counts|
          counts.each { |key, count| days[day][key] += count.to_i } if period.covers_day?(day)
        end
      end
    end

    # Every page's together, as a campaign's link can land anywhere.
    def campaigns_within(period)
      only(:campaignsByDay).each_with_object(Hash.new(0)) do |page_view, totals|
        page_view.campaigns_within(period).each do |key, count|
          totals[key] += count
        end
      end
    end

    # The blog's safeKey swaps dots for underscores, which can't be swapped
    # back here, since campaign names have underscores of their own; and it
    # cuts a key at 256 characters, so a long one can lose its later parts.
    # Keys counted before content, term and id were kept have only the
    # first three parts.
    def campaign(key)
      parts = key.to_s.split("|", Campaign.members.size)
      Campaign.new(*Campaign.members.each_index.map do |index|
        parts[index].presence || NO_CAMPAIGN_PART
      end)
    end

    def to_csv(page_views = order(visitor_count: :desc), period: nil)
      since = engaged_first_day
      # Blank before counting began, as a zero would read as nobody reading.
      engaged_counted = since && (period.nil? || period.to >= since)
      CSV.generate do |csv|
        csv << (period ? PERIOD_CSV_HEADERS : CSV_HEADERS)
        page_views.each do |page_view|
          countries = if period
            page_view.countries_within(period)
          else
            page_view.countries
          end
          engaged = (period ? page_view.engaged_within(period) : page_view.engaged_count) if engaged_counted
          csv << [
            page_view.url,
            *(period ? [page_view.views_within(period), engaged, page_view.bots_within(period)] : [page_view.visitor_count, page_view.unique_visitor_count, engaged, page_view.bot_count]),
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
