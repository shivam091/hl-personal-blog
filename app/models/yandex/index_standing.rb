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
      @exclusions ||= UrlStatus.where(state: "excluded").pluck(:excluded_reason).tally
        .map { |code, count| [UrlStatus::REASONS.fetch(code, code) || "No reason given", count] }
        .sort_by { |reason, count| [-count, reason] }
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
      @states ||= UrlStatus.pluck(:state).tally
    end

    def health
      @health ||= HealthDay.order(date: :desc).limit(SiteHealthSyncService::DAYS).to_a
    end
  end
end
