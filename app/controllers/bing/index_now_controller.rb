# encoding: UTF-8

module Bing
  class IndexNowController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(:q, field: :url, label: "URL contains", placeholder: "e.g. /tutorials/")
    ].freeze
    STATUS_TABS = Filtering::Tabs.new(:status, field: nil, label: "Filter by status",
      choices: {
        "waiting" => ["Waiting", CrawledPage::INDEX_NOW_WAITING],
        "accepted" => ["Up to date", {"$nor" => [CrawledPage::INDEX_NOW_WAITING]}],
        "refused" => ["Refused", {:index_now_error.ne => nil}],
        "removed" => ["Removed", {:removed_from_sitemap_at.ne => nil}]
      })
    LIST_LAYOUT = "index_now"

    def show
      @submission = IndexNowSubmission.new
      load_list
    end

    def submit
      @submission = IndexNowSubmission.new(params.expect(index_now_submission: %i[pages since]))

      if @submission.valid?
        count = @submission.scope.count
        @submission.enqueue
        redirect_to bing_index_now_path, status: :see_other,
          notice: "Sending #{helpers.pluralize(count, "page")} to IndexNow in the background. Refresh in a moment to see the results."
      else
        load_list
        render :show, status: :unprocessable_content
      end
    end

    def submit_selected
      ids = Array(params[:ids]).compact_blank
      return redirect_back_or_to bing_index_now_path, alert: "Select the pages to send first.", status: :see_other if ids.empty?

      request = SyncRequest.create!(kind: "index_now", trigger: "admin")
      IndexNowSubmitJob.perform_later(ids: ids, request_id: request.id.to_s)
      redirect_back_or_to bing_index_now_path, status: :see_other,
        notice: "Sending #{helpers.pluralize(ids.size, "page")} to IndexNow in the background. Refresh in a moment to see the results."
    end

    private

    def load_list
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      @pagination = @layout.pagination(@sorting.apply(@filtering.apply(CrawledPage.all)), params)
      @pages = @pagination.records
      # Only pages with views link there, since the rest would open on not found.
      @viewed_paths = PageView.where(:_id.in => @pages.filter_map { |page| IndexCoverage.path_of(page.url) }).pluck(:_id).to_set
      @tab_counts = @filtering.tab_counts(CrawledPage.all)
      @waiting_count = CrawledPage.index_now_waiting.count
      @page_count = CrawledPage.in_sitemap.count
    end
  end
end
