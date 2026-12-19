# encoding: UTF-8

module Reports
  class RankingOpportunitiesController < ApplicationController
    include BlogStatsFilters
    include SearchEngineChoice

    def index
      load_engine(all: true)
      if @engine.google?
        load_blog_stats
        @country = @stats.country
      else
        @period = Period.new(params)
      end
      google_ai = Google::SearchConsole::GenerativeAiSummary.new(@period)
      @ai_gaps = Google::SearchConsole::AiGaps.new(google_ai) if @engine.google?
      @ai_pages = AiPageFigures.new(
        google: (google_ai if @engine.google? || @engine.all?),
        bing: (Bing::AiSearch.new(@period) if @engine.key == "bing" || @engine.all?)
      )
      @opportunities = if @engine.all?
        AllEnginesOpportunities.new(@period, engines: engine_summaries)
      else
        SearchOpportunities.new(
          @period,
          summary: engine_summary(country: @country)
        )
      end

      respond_to do |format|
        format.html
        format.csv do
          exports = SearchOpportunities::EXPORTS
          export = params[:export].presence_in(exports.keys) ||
                     exports.keys.first
          name_parts = ["ranking-opportunities"]
          name_parts << @engine.key unless @engine.google?
          name_parts << export
          send_csv @opportunities.to_csv(export, ai_pages: @ai_pages),
                   filename: "#{name_parts.join("-")}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{@engine.label}: #{exports[export]}, #{@period}"
        end
      end
    end
  end
end
