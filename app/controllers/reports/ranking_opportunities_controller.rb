# encoding: UTF-8

module Reports
  class RankingOpportunitiesController < ApplicationController
    include BlogStatsFilters
    include SearchEngineChoice

    def index
      load_engine
      if @engine.google?
        load_blog_stats
        @country = @stats.country
        @ai_gaps = Google::SearchConsole::AiGaps.new(Google::SearchConsole::GenerativeAiSummary.new(@period))
      else
        @period = Period.new(params)
      end
      @opportunities = SearchOpportunities.new(
        @period,
        summary: engine_summary(country: @country)
      )

      respond_to do |format|
        format.html
        format.csv do
          exports = SearchOpportunities::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          send_csv @opportunities.to_csv(export),
                   filename: "#{["ranking-opportunities", (@engine.key unless @engine.google?), export].compact.join("-")}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{@engine.label}: #{exports[export]}, #{@period}"
        end
      end
    end
  end
end
