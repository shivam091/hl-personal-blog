# encoding: UTF-8

module Bing
  # Visits Mixpanel saw arrive from Bing search, to read against the clicks
  # Bing counted: the two never match exactly, as a blocked tracker loses a
  # visit and a click that never loads the page is still a click, but a gap
  # that grows says one of them stopped counting.
  class Visits
    ENGINE = "bing"

    attr_reader :period

    def initialize(period)
      @period = period
    end

    def any?(within = period)
      days_with_data(within).any?
    end

    def total(within = period)
      sessions(within).size
    end

    # Nil on days Mixpanel wasn't synced for, so a gap in the import isn't
    # drawn as nobody coming.
    def daily(within = period)
      by_date = sessions(within).group_by(&:date).transform_values(&:size)
      synced = days_with_data(within)
      (within.from..within.to).map { |date| by_date.fetch(date, 0) if synced.include?(date) }
    end

    # By the page each visit began on, as Bing counts a click on the page
    # it led to.
    def by_page(within = period)
      sessions(within).group_by(&:landing_path).transform_values(&:size)
    end

    private

    def sessions(within)
      @sessions ||= {}
      @sessions[within.key] ||= Mixpanel::Session.human.where(date: within.from..within.to, search_engine: ENGINE)
        .only(:date, :landing_path).to_a
    end

    def days_with_data(within)
      @days ||= {}
      @days[within.key] ||= Mixpanel::Event.where(date: within.from..within.to).distinct(:date).map(&:to_date).to_set
    end
  end
end
