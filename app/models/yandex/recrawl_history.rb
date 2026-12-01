# encoding: UTF-8

module Yandex
  class RecrawlHistory
    def initialize(requests)
      @rows = requests.pluck(:requested_at, :state).select(&:first).map do |time, state|
        [time.in_time_zone.to_date, state]
      end
    end

    def any?
      @rows.any?
    end

    # Bars for every day of a long run are too thin to tell apart.
    def per
      @per ||= ChartGranularity.opening(span, since: span.from).to_sym
    end

    # Days nothing was asked for are kept, or a gap in the requests wouldn't
    # show.
    def dates
      @dates ||= (span.from..span.to).map(&bucket).uniq
    end

    # A state Yandex adds later comes last, so the known ones keep their place.
    def states
      found = @rows.map(&:last).uniq
      (RecrawlRequest::STATES.keys & found) + (found - RecrawlRequest::STATES.keys).sort
    end

    def counts(state)
      tally = (@tallies ||= @rows.map { |date, given| [bucket.(date), given] }.tally)
      dates.map { |date| tally.fetch([date, state], 0) }
    end

    private

    def span
      @span ||= @rows.map(&:first).minmax.then do |from, to|
        Period::Days.new(from: from, to: to)
      end
    end

    def bucket
      ChartGranularity::BUCKETS.fetch(per.to_s)
    end
  end
end
