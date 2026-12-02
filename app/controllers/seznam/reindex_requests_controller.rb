# encoding: UTF-8

module Seznam
  class ReindexRequestsController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. /post/"
      ),
      Filtering::DateRange.new(
        :requested,
        field: :requested_at,
        label: "Requested"
      )
    ].freeze
    STATE_TABS = Filtering::Tabs.new(
      :state,
      field: :state,
      label: "Filter by state",
      choices: ReindexRequest::STATES.to_h do |state, label|
        [state, [label, state]]
      end
    )
    LIST_LAYOUT = "seznam_reindex_requests"

    def index
      # Filled on asking, so the limit is spent on pages picked on purpose.
      @waiting = ReindexRequest.waiting_urls
      @url_list = UrlList.new(urls: (@waiting.first(ReindexSubmitService::MAX_URLS).join("\n") if params[:fill] == "waiting"))
      load_page
    end

    def create
      @url_list = UrlList.new(params.expect(seznam_url_list: [:urls]))

      if @url_list.valid?
        urls = @url_list.list
        request = SyncRequest.create!(
          kind: "seznam_reindex_submission",
          trigger: "admin",
          limit: urls.size
        )
        ReindexSubmitJob.perform_later(urls: urls, request_id: request.id.to_s)
        redirect_to seznam_reindex_requests_path,
                    status: :see_other,
                    notice: "Asking Seznam to reindex #{helpers.pluralize(urls.size, "page")} in the background. Refresh in a moment to see what it took."
      else
        load_page
        render :index, status: :unprocessable_content
      end
    end

    private

    def load_page
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      requests = @sorting.apply(@filtering.apply(ReindexRequest.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(requests, params)
          @requests = @pagination.records
          @tab_counts = @filtering.tab_counts(ReindexRequest.all)
          @waiting_count = (@waiting || ReindexRequest.waiting_urls).size
          @left = ReindexSubmitService.left
        end
        format.csv do
          send_csv ReindexRequest.to_csv(requests),
                   filename: "seznam-reindex-requests-#{Date.current.iso8601}.csv"
        end
      end
    end
  end
end
