# encoding: UTF-8

module Yandex
  class RecrawlRequestsController < ApplicationController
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
      choices: RecrawlRequest::STATES.to_h do |state, label|
        [state.downcase, [label, state]]
      end
    )
    LIST_LAYOUT = "yandex_recrawl_requests"

    def index
      # Filled on asking, so the quota is spent on pages picked on purpose.
      @waiting = RecrawlRequest.waiting_urls
      @url_list = UrlList.new(urls: (@waiting.first(RecrawlSubmitService::MAX_URLS).join("\n") if params[:fill] == "waiting"))
      load_page
    end

    def create
      @url_list = UrlList.new(params.expect(yandex_url_list: [:urls]))

      if @url_list.valid?
        urls = @url_list.list
        request = SyncRequest.create!(
          kind: "yandex_recrawl_submission",
          trigger: "admin",
          limit: urls.size
        )
        RecrawlSubmitJob.perform_later(urls: urls, request_id: request.id.to_s)
        redirect_to yandex_recrawl_requests_path,
                    status: :see_other,
                    notice: "Asking Yandex to crawl #{helpers.pluralize(urls.size, "page")} again in the background. Refresh in a moment to see what it took."
      else
        load_page
        render :index, status: :unprocessable_content
      end
    end

    def sync
      SyncRequest.enqueue("yandex_recrawls")
      redirect_to yandex_recrawl_requests_path,
                  notice: "Asking Yandex what came of each request in the background. Refresh in a moment to see."
    end

    private

    def load_page
      @layout = list_layout
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params, tiebreaker: :url)
      requests = @sorting.apply(@filtering.apply(RecrawlRequest.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(requests, params)
          @requests = @pagination.records
          @tab_counts = @filtering.tab_counts(RecrawlRequest.all)
          @history = RecrawlHistory.new(@filtering.searched(RecrawlRequest.all))
          @waiting_count = (@waiting || RecrawlRequest.waiting_urls).size
          @quota = RecrawlSubmitService.quota
        end
        format.csv do
          send_csv RecrawlRequest.to_csv(requests),
                   filename: "yandex-recrawl-requests-#{Date.current.iso8601}.csv"
        end
      end
    end
  end
end
