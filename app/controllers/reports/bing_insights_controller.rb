# encoding: UTF-8

module Reports
  # A report of its own rather than a source on Google insights, since Bing
  # splits nothing by country for a period and is read beside Google's figures, the AI
  # uploads and Mixpanel's visits, which Google insights has no place for.
  class BingInsightsController < ApplicationController
    CHARTS = %i[clicks impressions branded share visits citations].freeze
    FIGURE_CHARTS = %i[share weekdays branded citations].freeze

    def index
      @period = Period.new(params)
      @filtering = Filtering.new(params)
      @card_granularities = CHARTS.index_with do |card|
        ChartGranularity.new(
          params,
          period: @period,
          since: ChartGranularity::NEW_SOURCES_SINCE,
          param: :"#{card}_by"
        )
      end
      @chart_figures = ChartFigure.for_cards(params, FIGURE_CHARTS)
      @search = Bing::Insights.new(@period)
      @engines = EngineComparison.new(
        @period,
        engine: @search,
        google: Google::SearchConsole::Summary.new(@period)
      )
      @visits = Bing::Visits.new(@period)
      @ai = Bing::AiSearch.new(@period)
      @query_groups = Bing::QueryGroups.new(@period)
      @previous_query_groups = Bing::QueryGroups.new(@period.previous) if @search.compared?

      respond_to do |format|
        format.html do
          @stats = BlogStats.new(@period)
          @countries, @devices = %w[countries devices].map do |kind|
            Bing::UploadedBreakdown.new(kind)
          end
        end
        format.csv do
          exports = Bing::Insights::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          send_csv @search.to_csv(export, engines: @engines, visits: @visits, ai: @ai),
                   filename: "bing-insights-#{export}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{exports[export]}, #{@period}"
        end
      end
    end
  end
end
