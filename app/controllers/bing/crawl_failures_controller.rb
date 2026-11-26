# encoding: UTF-8

module Bing
  class CrawlFailuresController < ApplicationController
    def show
      @date = Date.iso8601(params[:date])
      @failures = CrawlFailure.on(@date).order(at: :desc).to_a
      @counted = CrawlStat.where(date: @date).first&.crawl_errors
      @first_day = CrawlFailure.first_day if @failures.empty?
    rescue Date::Error
      redirect_to bing_crawl_path, alert: "That isn't a date."
    end
  end
end
