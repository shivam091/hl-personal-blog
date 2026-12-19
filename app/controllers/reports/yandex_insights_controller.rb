# encoding: UTF-8

module Reports
  # A report of its own rather than a source on Google insights, since Yandex
  # gives no whole-site figures by country and is read beside Google's figures
  # and Mixpanel's visits, which Google insights has no place for.
  class YandexInsightsController < ApplicationController
    CHARTS = %i[clicks impressions branded share visits].freeze

    def index
      @period = Period.new(params)
      @filtering = Filtering.new(params)
      @card_granularities = CHARTS.index_with do |card|
        ChartGranularity.new(params, period: @period, param: :"#{card}_by")
      end
      @search = Yandex::Insights.new(@period)
      @engines = EngineComparison.new(
        @period,
        engine: @search,
        google: Google::SearchConsole::Summary.new(@period)
      )
      @visits = Yandex::Visits.new(@period)
      @query_groups = Yandex::QueryGroups.new(@period)
      @previous_query_groups = Yandex::QueryGroups.new(@period.previous) if @search.compared?

      respond_to do |format|
        format.html
        format.csv do
          exports = Yandex::Insights::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          send_csv @search.to_csv(export, engines: @engines, visits: @visits),
                   filename: "yandex-insights-#{export}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{exports[export]}, #{@period}"
        end
      end
    end
  end
end
