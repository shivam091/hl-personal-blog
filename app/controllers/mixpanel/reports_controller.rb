# encoding: UTF-8

module Mixpanel
  class ReportsController < BaseController
    before_action :load_report, except: [:sync, :annotate]
    before_action :load_page_search, only: :pages
    # Every tab's tables and charts by one route, so an export always follows the page's period and search.
    before_action :send_export, if: -> { request.format.csv? }, except: [:sync, :annotate]

    # Choices rather than any number, as each day is one of the project's
    # 60 export queries an hour.
    SYNC_DAYS = [SyncService::DEFAULT_DAYS, 7, 28, SyncService::MAX_DAYS].freeze
    ISSUE_LABELS = {
      "rage_click" => "Rage clicks",
      "dead_click" => "Dead clicks",
      "js_error" => "Script errors"
    }.freeze
    PAGE_SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :path,
        label: "Page contains",
        placeholder: "e.g. /post/ or css-grid"
      )
    ].freeze
    PAGES_LAYOUT = "mixpanel_pages"

    def overview
      @visitors_by = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE,
        param: :visitors_by
      )
      @quality_by = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE,
        param: :quality_by
      )
    end

    def pages
      @sorting = @layout.sorting(params)
      pages = if @page_match
        @report.pages.select { |page| @page_match.(page.path) }
      else
        @report.pages
      end
      @pagination = @layout.pagination(
        LoadedRows.new(@sorting.sort_rows(pages, tiebreak: ->(page) {
          page.path
        }) { |page, column| page.public_send(column) }),
        params
      )
    end

    def acquisition; end

    def conversions; end

    def retention
      @new_returning_by = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE,
        param: :new_returning_by
      )
    end

    def interactions; end

    def search; end

    def web_vitals; end

    def issues
      @issue_clearances = IssueClearance::KINDS.keys.index_with do |kind|
        IssueClearance.new(kind: kind)
      end
    end

    def clear_issues
      clearance = IssueClearance.new(
        kind: params[:kind],
        **params.expect(mixpanel_issue_clearance: %i[from to]).to_h.symbolize_keys
      )

      if clearance.valid?
        count = clearance.clear
        label = ISSUE_LABELS.fetch(clearance.kind).downcase.singularize
        redirect_to mixpanel_issues_path,
                    notice: "Cleared #{helpers.pluralize(count, label)} from #{l(clearance.from)} to #{l(clearance.to)}."
      else
        # So the report behind the reopened dialog stays as it was while the
        # dates are fixed.
        issues
        @issue_clearances[clearance.kind] = clearance
        render :issues, status: :unprocessable_content
      end
    end

    def sync
      days = params[:days].to_i.presence_in(SYNC_DAYS) ||
               SyncService::DEFAULT_DAYS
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

    def list_layout
      ListLayout.find(PAGES_LAYOUT) if action_name == "pages"
    end

    def load_page_search
      @filtering = @layout.filtering(params, fields: PAGE_SEARCH_FIELDS)
      @page_match = page_match(@filtering.values[:q])
    end

    def send_export
      exports = Exports::Base.for(action_name)
      raise ActionController::RoutingError, "No CSV for Mixpanel #{action_name}" unless exports

      key = params[:export].presence_in(exports::TABLES.keys) ||
              exports::TABLES.keys.first
      label = exports::TABLES.fetch(key).first
      send_csv exports.new(@report, page_match: @page_match).to_csv(key),
               filename: "mixpanel-#{action_name.dasherize}-#{key}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
               detail: "Mixpanel #{action_name.humanize.downcase}: #{label}, #{@period}"
    end

    # Matched here rather than by the field's scope, as the report's pages are worked out in memory, not queried.
    # Nil with nothing searched, so every page is kept.
    def page_match(text)
      text && ->(path) { path.to_s.downcase.include?(text.downcase) }
    end
  end
end
