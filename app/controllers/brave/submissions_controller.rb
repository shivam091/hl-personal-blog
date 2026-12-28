# encoding: UTF-8

module Brave
  # Brave takes pages only through a public form, so they're submitted by hand
  # there and marked here, which is all that keeps one from being sent twice.
  class SubmissionsController < ApplicationController
    SEARCH_FIELDS = IndexStatusesController::SEARCH_FIELDS
    STATUS_TABS = Filtering::Tabs.new(:status, field: nil, label: "Filter by status",
      choices: {
        "due" => ["To submit", -> { {:_id.in => PageStatus.page_ids_in(PageStatus::DUE)} }],
        "submitted" => ["Submitted", -> { {:_id.in => PageStatus.page_ids_in(PageStatus::SENT)} }],
        "in_brave" => ["Already in Brave", -> { {:_id.in => PageStatus.page_ids_in([:in_brave])} }]
      })
    LIST_LAYOUT = "brave_submissions"
    NEXT_PAGES = 10

    def index
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      pages = @sorting.apply(@filtering.apply(SitemapPage.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(pages, params)
          @pages = @pagination.records
          @statuses = PageStatus.where(:sitemap_page_id.in => @pages.map(&:id)).index_by(&:sitemap_page_id)
          @viewed_paths = PageView.paths_with_views(@pages.map(&:url))
          @tab_counts = @filtering.tab_counts(SitemapPage.all)
          @next_pages = PageStatus.due_pages(NEXT_PAGES)
        end
        format.csv { send_csv PageStatus.to_csv(pages), filename: "brave-url-submission-#{Date.current.iso8601}.csv" }
      end
    end

    def create
      pages = SitemapPage.where(:_id.in => selected_ids).to_a
      return redirect_back_or_to brave_submissions_path, alert: "Select the pages you submitted first.", status: :see_other if pages.empty?

      count = PageStatus.mark_submitted(pages)
      redirect_back_or_to brave_submissions_path, notice: "Marked #{helpers.pluralize(count, "page")} as submitted to Brave.", status: :see_other
    end

    def destroy
      page = SitemapPage.find(params[:id])
      PageStatus.where(sitemap_page_id: page.id).update_all("$unset" => {submitted_at: 1})
      redirect_back_or_to brave_submissions_path, notice: "#{page.url} is no longer marked as submitted.", status: :see_other
    end
  end
end
