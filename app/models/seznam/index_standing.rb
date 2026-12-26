# encoding: UTF-8

module Seznam
  # Whatever the period, since Seznam says how a page stands only as of now.
  class IndexStanding
    def any?
      checked.positive? || days.any?
    end

    def checked
      states.values.sum
    end

    def indexed
      states.fetch("indexed", 0)
    end

    def states
      @states ||= statuses.pluck(:state).tally.sort_by do |state, count|
        [-count, state]
      end.to_h
    end

    # A sync can bring some figures without the others, so they don't all end
    # on the same day.
    def latest(field)
      days.find { |day| day[field] }
    end

    private

    # A page gone from the sitemap is no longer checked, so its last answer
    # would count for good.
    def statuses
      UrlStatus.where(:sitemap_page_id.in => SitemapPage.in_sitemap.pluck(:_id))
    end

    def days
      @days ||= IndexDay.order(date: :desc).limit(IndexingController::DAYS).to_a
    end
  end
end
