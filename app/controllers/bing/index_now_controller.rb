# encoding: UTF-8

module Bing
  class IndexNowController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. /tutorials/"
      )
    ].freeze
    STATUS_TABS = Filtering::Tabs.new(
      :status,
      field: nil,
      label: "Filter by status",
      choices: {
        "waiting" => [
          "Waiting",
          -> { {:_id.in => IndexNowPage.waiting_page_ids} }
        ],
        "accepted" => [
          "Up to date",
          -> { {:_id.nin => IndexNowPage.waiting_page_ids} }
        ],
        "refused" => [
          "Refused",
          -> { {:_id.in => IndexNowPage.refused_page_ids} }
        ],
        "removed" => ["Removed", {:removed_from_sitemap_at.ne => nil}]
      }
    )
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
        redirect_to bing_index_now_path,
                    status: :see_other,
                    notice: "Sending #{helpers.pluralize(count, "page")} to IndexNow in the background. Refresh in a moment to see the results."
      else
        load_list
        render :show, status: :unprocessable_content
      end
    end

    def submit_selected
      ids = selected_ids
      if ids.empty?
        redirect_back_or_to bing_index_now_path,
                            alert: "Select the pages to send first.",
                            status: :see_other and return
      end

      request = SyncRequest.create!(kind: "index_now", trigger: "admin")
      IndexNowSubmitJob.perform_later(ids: ids, request_id: request.id.to_s)
      redirect_back_or_to bing_index_now_path,
                          status: :see_other,
                          notice: "Sending #{helpers.pluralize(ids.size, "page")} to IndexNow in the background. Refresh in a moment to see the results."
    end

    private

    def load_list
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      @pagination = @layout.pagination(@sorting.apply(@filtering.apply(SitemapPage.all)), params)
      @pages = @pagination.records
      @sent = IndexNowPage.where(:sitemap_page_id.in => @pages.map(&:id)).index_by(&:sitemap_page_id)
      @viewed_paths = PageView.paths_with_views(@pages.map(&:url))
      @tab_counts = @filtering.tab_counts(SitemapPage.all)
      @waiting_count = IndexNowPage.waiting_page_ids.size
      @page_count = SitemapPage.in_sitemap.count
    end
  end
end
