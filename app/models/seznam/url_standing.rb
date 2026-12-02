# encoding: UTF-8

module Seznam
  # How the pages a URL status search finds stand, for its charts.
  class UrlStanding
    # Upper bounds in days, freshest first, so the bars run from fresh to
    # stale.
    CRAWL_AGES = {
      "Within a day" => 1,
      "2–7 days" => 7,
      "8–30 days" => 30,
      "Over 30 days" => nil
    }.freeze
    NEVER_CRAWLED = "Never crawled"

    def initialize(scope, now: Time.current)
      @statuses = scope.only(:state, :last_crawled_at).to_a
      @now = now
    end

    def any?
      @statuses.any?
    end

    def total
      @statuses.size
    end

    def states
      @statuses.map(&:state).tally.sort_by do |state, count|
        [-count, state]
      end.to_h
    end

    # Every band is kept, so an empty one shows there's nothing in it.
    def crawl_ages
      ages = CRAWL_AGES.keys.index_with(0).merge(NEVER_CRAWLED => 0)
      @statuses.each do |status|
        ages[crawl_age(status.last_crawled_at)] += 1
      end
      ages
    end

    private

    def crawl_age(crawled_at)
      return NEVER_CRAWLED unless crawled_at

      days = (@now - crawled_at) / 1.day
      CRAWL_AGES.find { |_, most| most.nil? || days <= most }.first
    end
  end
end
