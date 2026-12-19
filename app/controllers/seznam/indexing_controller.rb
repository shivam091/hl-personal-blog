# encoding: UTF-8

module Seznam
  class IndexingController < ApplicationController
    INDEXED_COLOR = "#047857"
    DOWNLOADED_COLOR = "#1d4ed8"
    REDIRECTED_COLOR = "#a16207"
    FAILED_COLOR = "#b91c1c"
    DAYS = 90
    LINKS_SHOWN = 25

    def show
      respond_to do |format|
        format.html do
          @days = IndexDay.where(:date.gte => Date.current - DAYS).order(date: :asc).to_a
          @errors = SampleUrl.where(kind: "error").newest.to_a
          @redirects = SampleUrl.where(kind: "redirect").newest.to_a
          @outside_sitemap = SampleUrl.indexed_outside_sitemap
          @span = Period.new({
            from: (Date.current - DAYS).iso8601,
            to: Date.current.iso8601
          })
          @search_visits = Visits.new(@span)
          @assistant_visits = AssistantVisits.new(@span)
          @granularity = ChartGranularity.new(
            params,
            period: @span,
            since: @days.first&.date
          )
          @visits_by = ChartGranularity.new(
            params,
            period: @span,
            param: :visits_by,
            since: ChartGranularity::NEW_SOURCES_SINCE
          )
        end
        format.csv do
          send_csv IndexDay.to_csv(IndexDay.order(date: :desc)),
                   filename: "seznam-indexing-#{Date.current.iso8601}.csv"
        end
      end
    end

    def sync
      SyncRequest.enqueue("seznam_indexing")
      redirect_to seznam_indexing_path,
                  notice: "Syncing crawl and indexing from Seznam Webmaster in the background. Refresh in a moment to see how the site stands."
    end
  end
end
