# encoding: UTF-8

module Yandex
  # Whatever the period, since Yandex says how a page stands only as of now.
  class IndexStanding
    def any?
      checked.positive? || health.any? || problems.any?
    end

    def checked
      states.values.sum
    end

    def in_search
      states.fetch("in_search", 0)
    end

    # Most common first, since one cause often explains most of them.
    def exclusions
      @exclusions ||= statuses.where(state: "excluded").pluck(:excluded_reason).tally
        .sort_by { |code, count| [-count, code.to_s] }
    end

    # The latest day with each figure, since Yandex's histories don't all
    # end on the same one.
    def latest(field)
      health.find { |day| day[field] }
    end

    def problems
      @problems ||= SiteProblem.by_severity.select(&:found?)
    end

    private

    def states
      @states ||= statuses.pluck(:state).tally
    end

    # A page gone from the sitemap is no longer checked, so its last answer
    # would count for good.
    def statuses
      UrlStatus.where(:sitemap_page_id.in => SitemapPage.in_sitemap.pluck(:_id))
    end

    def health
      @health ||= HealthDay.order(date: :desc).limit(SiteHealthSyncService::DAYS).to_a
    end
  end
end
