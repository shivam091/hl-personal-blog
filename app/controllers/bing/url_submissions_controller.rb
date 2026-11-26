# encoding: UTF-8

module Bing
  class UrlSubmissionsController < ApplicationController
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :url,
        label: "URL contains",
        placeholder: "e.g. /post/"
      ),
      Filtering::DateRange.new(
        :submitted,
        field: :submitted_at,
        label: "Submitted"
      )
    ].freeze
    STATUS_TABS = Filtering::Tabs.new(
      :status,
      field: nil,
      label: "Filter by status",
      choices: UrlSubmission::STATUS_TABS
    )
    LIST_LAYOUT = "bing_url_submissions"

    def index
      # Filled on asking, so the quota is spent on pages picked on purpose.
      @waiting = UrlSubmission.waiting_urls
      @url_list = UrlList.new(urls: (@waiting.first(UrlSubmitService::BATCH_SIZE).join("\n") if params[:fill] == "waiting"))
      load_page
    end

    def create
      @url_list = UrlList.new(params.expect(bing_url_list: [:urls]))

      if @url_list.valid?
        urls = @url_list.list
        request = SyncRequest.create!(
          kind: "bing_url_submission",
          trigger: "admin",
          limit: urls.size
        )
        UrlSubmitJob.perform_later(urls: urls, request_id: request.id.to_s)
        redirect_to bing_url_submissions_path,
                    status: :see_other,
                    notice: "Submitting #{helpers.pluralize(urls.size, "URL")} to Bing in the background. Refresh in a moment to see Bing's answer."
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
      submissions = @sorting.apply(@filtering.apply(UrlSubmission.all))

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(submissions, params)
          @submissions = @pagination.records
          @tab_counts = @filtering.tab_counts(UrlSubmission.all)
          @waiting_count = (@waiting || UrlSubmission.waiting_urls).size
          @quota = UrlSubmitService.quota
        end
        format.csv do
          send_csv UrlSubmission.to_csv(submissions),
                   filename: "bing-url-submissions-#{Date.current.iso8601}.csv"
        end
      end
    end
  end
end
