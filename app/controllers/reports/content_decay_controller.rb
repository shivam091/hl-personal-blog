# encoding: UTF-8

module Reports
  class ContentDecayController < ApplicationController
    FILTER_FIELDS = [
      Filtering::Select.new(
        :type,
        field: :type,
        label: "Type",
        blank_label: "Every type",
        choices: FeedEntry::TYPES.index_with(&:capitalize)
      ),
      Filtering::Select.new(
        :min_age,
        field: :min_age,
        label: "Not updated for",
        blank_label: "Any time",
        choices: ContentDecay::MIN_AGES
      )
    ].freeze

    def show
      @period = Period.new(params)
      @filtering = Filtering.new(params, fields: FILTER_FIELDS)
      search = Google::SearchConsole::Summary.new(@period)
      @decay = ContentDecay.new(
        ContentStats.new(BlogStats.new(@period), search: search),
        [search, Bing::Insights.new(@period), Yandex::Insights.new(@period)].map do |summary|
          SearchOpportunities.new(@period, summary: summary)
        end,
        ai_pages: AiPageFigures.new(
          google: Google::SearchConsole::GenerativeAiSummary.new(@period),
          bing: Bing::AiSearch.new(@period)
        ),
        type: @filtering.values[:type],
        min_age_months: @filtering.values[:min_age]
      )

      respond_to do |format|
        format.html
        format.csv do
          send_csv @decay.to_csv,
                   filename: "content-decay-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: ["Content decay", @period, *@filtering.chips.map(&:first)].join(", ")
        end
      end
    end
  end
end
