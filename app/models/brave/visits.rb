# encoding: UTF-8

module Brave
  # By the referring site, as Mixpanel doesn't name Brave as a search engine.
  class Visits < EngineVisits
    # The search host alone, so a link followed from Brave's own site or
    # community isn't read as a search.
    HOST = "search.brave.com"

    def to_csv
      CSV.generate do |csv|
        csv << ["Date", "Visits from Brave"]
        (period.from..period.to).zip(daily).each { |date, visits| csv << [date.iso8601, visits] if period.covers?(date) }
      end
    end

    private

    def arrivals(sessions)
      sessions.where(referring_domain: HOST)
    end
  end
end
