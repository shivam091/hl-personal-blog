# encoding: UTF-8

class ContentReportsController < ApplicationController
  include BlogStatsFilters

  # Shaped like the other list states, so changing the period or country
  # keeps what's picked.
  Picks = Struct.new(:decay_months, :calendar_type, :gaps_type) do
    def query
      {decay_months: (decay_months unless decay_months == ContentStats::DECAY_MONTHS), calendar_type: calendar_type, gaps_type: gaps_type}.compact
    end
  end

  def show
    load_blog_stats
    @search = Google::SearchConsole::Summary.new(@period)
    @content = ContentStats.new(@stats, search: @search, engines: [Bing::Insights.new(@period), Yandex::Insights.new(@period)])
    @picks = Picks.new(params[:decay_months].to_i.presence_in(ContentStats::DECAY_SPANS) || ContentStats::DECAY_MONTHS,
      *%i[calendar_type gaps_type].map { |type| params[type].presence_in(FeedEntry::TYPES) })
    @ai = Google::SearchConsole::GenerativeAiSummary.new(@period)

    respond_to do |format|
      format.html
      format.csv do
        exports = ContentStats::EXPORTS
        export = params[:export].presence_in(exports.keys) || exports.keys.first
        name = export == exports.keys.first ? "content" : "content-#{export}"

        send_csv @content.to_csv(export),
                 filename: "#{name}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                 detail: "#{exports[export]}, #{@period}"
      end
    end
  end
end
