# encoding: UTF-8

class ConsentReportsController < ApplicationController
  include BlogStatsFilters

  def show
    load_blog_stats
    @consent = ConsentStats.new(@period, country: @stats.country)
    @health = @consent.banner_health

    respond_to do |format|
      format.html
      format.csv do
        send_csv @consent.to_csv,
                 filename: "consent-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                 detail: "Consent, #{@period}"
      end
    end
  end
end
