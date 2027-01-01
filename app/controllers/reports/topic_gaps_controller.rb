# encoding: UTF-8

module Reports
  class TopicGapsController < ApplicationController
    include SearchEngineChoice

    def index
      load_engine(all: true)
      @period = Period.new(params)
      filter_fields = []
      filter_fields << country_field if @engine.google?
      filter_fields << impressions_field
      @filtering = Filtering.new(params, fields: filter_fields)
      country = @filtering.values[:country]
      @gaps = TopicGaps.new(
        @period,
        engine: engine_summary(country: country),
        country: country,
        min_impressions: (@filtering.values[:min_impressions] || TopicGaps::DEFAULT_MIN_IMPRESSIONS).to_i
      )

      respond_to do |format|
        format.html
        format.csv do
          export = params[:export].presence_in(TopicGaps::EXPORTS.keys) ||
                     TopicGaps::EXPORTS.keys.first
          # The blog's own search has nothing to do with the engine picked.
          engine = @engine if export == "queries"
          name_parts = ["topic-gaps"]
          name_parts << engine.key if engine && !engine.google?
          name_parts << export
          send_csv @gaps.to_csv(export),
                   filename: "#{name_parts.join("-")}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: [engine&.label, TopicGaps::EXPORTS[export], @period, *@filtering.chips.map(&:first)].compact.join(", ")
        end
      end
    end

    private

    # Only countries Search Console has queries from in the period, so none
    # offered reads as empty.
    def country_field
      codes = @period.apply(Google::SearchConsole::QueryCountryStat).distinct(:country).compact.sort
      Filtering::Select.new(
        :country,
        field: :country,
        label: "Country",
        blank_label: "All countries",
        choices: codes.index_with { |code| helpers.country_label(code) }
      )
    end

    def impressions_field
      Filtering::Select.new(
        :min_impressions,
        field: :min_impressions,
        label: "Impressions",
        blank_label: "#{TopicGaps::DEFAULT_MIN_IMPRESSIONS}+",
        choices: TopicGaps::MIN_IMPRESSIONS.except(TopicGaps::DEFAULT_MIN_IMPRESSIONS.to_s)
      )
    end
  end
end
