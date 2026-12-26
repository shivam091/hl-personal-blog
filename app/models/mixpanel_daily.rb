# encoding: UTF-8

# Mixpanel's sessions and visitors day by day, for a period and a country,
# so the dashboard's tiles can draw how each moved rather than only a total.
class MixpanelDaily
  attr_reader :period, :country

  def initialize(period, country: nil)
    @period = period
    @country = country
  end

  def sessions
    each_day(&:size)
  end

  def visitors
    each_day { |list| list.map(&:visitor_id).uniq.size }
  end

  private

  # Nil on days not synced, so a gap in the import isn't drawn as nobody
  # coming.
  def each_day
    by_date = sessions_by_date
    (period.from..period.to).map do |date|
      yield(by_date.fetch(date, [])) if synced.include?(date)
    end
  end

  def sessions_by_date
    @sessions_by_date ||= begin
      scope = period.apply(Mixpanel::Session.human)
      if country
        scope = scope.where(country: CountryCodes.criterion(country))
      end
      scope.only(:date, :device_id, :distinct_id).to_a.group_by(&:date)
    end
  end

  def synced
    @synced ||= Mixpanel::Event.synced_dates(period)
  end
end
