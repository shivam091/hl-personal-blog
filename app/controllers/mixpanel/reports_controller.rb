# encoding: UTF-8

module Mixpanel
  class ReportsController < BaseController
    before_action :load_report, except: [:sync, :annotate]

    # Choices rather than any number, as each day is one of the project's
    # 60 export queries an hour.
    SYNC_DAYS = [SyncService::DEFAULT_DAYS, 7, 28, SyncService::MAX_DAYS].freeze
    PAGE_SEARCH_FIELDS = [Filtering::Contains.new(:q, field: :path, label: "Page contains", placeholder: "e.g. /post/ or css-grid")].freeze

    def overview
      respond_to do |format|
        format.html
        format.csv do
          send_csv @report.to_csv, filename: "mixpanel-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv", detail: "Mixpanel daily figures, #{@period}"
        end
      end
    end

    def pages
      @filtering = Filtering.new(params, fields: PAGE_SEARCH_FIELDS)
      @page_match = page_match(@filtering.values[:q])
    end

    def acquisition; end

    def conversions; end

    def retention; end

    def interactions; end

    def search; end

    def web_vitals; end

    def issues; end

    def sync
      days = params[:days].to_i.presence_in(SYNC_DAYS) || SyncService::DEFAULT_DAYS
      SyncRequest.enqueue("mixpanel", **SyncRequest.range(days))
      redirect_back_or_to mixpanel_overview_path,
        notice: "Copying the last #{days} days of events from Mixpanel in the background, then rebuilding their sessions. Refresh in a moment."
    end

    def annotate
      SyncRequest.enqueue("mixpanel_annotations")
      redirect_back_or_to mixpanel_overview_path,
        notice: "Marking posts from the last #{AnnotationService::LOOKBACK_DAYS} days on Mixpanel's charts in the background."
    end

    private

    # Matched here rather than by the field's scope, as the report's pages are worked out in memory, not queried.
    # Nil with nothing searched, so every page is kept.
    def page_match(text)
      text && ->(path) { path.to_s.downcase.include?(text.downcase) }
    end
  end
end
