# encoding: UTF-8

module Yandex
  class SiteHealthController < ApplicationController
    IN_SEARCH_COLOR = "#047857"
    EXCLUDED_COLOR = "#b91c1c"
    QUALITY_COLOR = "#7c3aed"
    LINKS_COLOR = "#a16207"
    CRAWLED_COLOR = "#1d4ed8"
    # As far back as each sync reads, so the days shown are all kept up to date.
    DAYS = SiteHealthSyncService::DAYS
    LINKS_SHOWN = 25

    def show
      respond_to do |format|
        format.html do
          @days = HealthDay.where(:date.gte => Date.current - DAYS).order(date: :asc).to_a
          @span = Period.new({
            from: (Date.current - DAYS).iso8601,
            to: Date.current.iso8601
          })
          @granularity = ChartGranularity.new(
            params,
            period: @span,
            since: @days.first&.date
          )
          @problems = SiteProblem.by_severity
          @backlinks = Backlink.order(discovered_on: :desc, source_url: :asc).limit(LINKS_SHOWN).to_a
          @backlink_count = Backlink.count
          @broken_links = BrokenLink.listed.order(discovered_on: :desc, source_url: :asc).limit(LINKS_SHOWN).to_a
          @broken_link_count = BrokenLink.listed.count
          @crawl_problems = CrawlProblem.worst_first.limit(LINKS_SHOWN).to_a
          @crawl_problem_count = CrawlProblem.unmended.count
        end
        format.csv do
          send_csv HealthDay.to_csv(HealthDay.order(date: :desc)),
                   filename: "yandex-site-health-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("yandex_site_health")
      redirect_to yandex_site_health_path,
                  notice: "Syncing site health from Yandex Webmaster in the background. Refresh in a moment to see how the site stands."
    end
  end
end
