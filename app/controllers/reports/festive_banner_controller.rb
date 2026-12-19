# encoding: UTF-8

module Reports
  class FestiveBannerController < ApplicationController
    include BlogStatsFilters

    def show
      load_blog_stats
      @festive = FestiveBannerStats.new(@period, country: @stats.country)
      @granularity = ChartGranularity.new(params, period: @period)

      respond_to do |format|
        format.html do
          @impact = FestiveBannerImpact.new(@period)
          load_comparison if @period.compare?
        end
        format.csv do
          send_csv @festive.to_csv,
                   filename: "festive-banner-#{@period.from.iso8601}-to-" \
                             "#{@period.to.iso8601}.csv",
                   detail: "Festive banner, #{@period}"
        end
      end
    end

    private

    # The banner is split by country, so one country's closes can be set
    # against another's, as well as against an earlier period.
    def load_comparison
      @previous = @period.previous
      @previous_name = if @period.compare_countries?
        helpers.country_label(@period.compare_country)
      else
        @previous.to_s
      end
      before = FestiveBannerStats.new(
        @previous,
        country: @previous.country || @stats.country
      )
      # Nothing recorded then is a period from before the banner was counted,
      # not one where nobody closed it.
      @festive_before = before if before.any?
    end
  end
end
