# encoding: UTF-8

class ConsentReportsController < ApplicationController
  include BlogStatsFilters

  def show
    load_blog_stats
    @consent = ConsentStats.new(@period, country: @stats.country)
    @health = @consent.banner_health

    respond_to do |format|
      format.html { load_comparison if @period.compare? }
      format.csv do
        send_csv @consent.to_csv,
                 filename: "consent-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                 detail: "Consent, #{@period}"
      end
    end
  end

  private

  # The banner is split by country, so its answers can be set against another country's; views aren't, so
  # against another country they are left without an earlier figure.
  def load_comparison
    @previous = @period.previous
    @previous_name = @period.compare_countries? ? helpers.country_label(@period.compare_country) : @previous.to_s
    consent_before = ConsentStats.new(@previous, country: @previous.country || @stats.country)
    # Nothing recorded then is a period from before the banner was, not one where nobody saw it.
    @consent_before = consent_before if consent_before.any?
    return if @period.compare_countries?

    # Health is over every country, so it only has an earlier period to be set against.
    @health_before = consent_before.banner_health if @consent_before
    states_before = consent_before.views_by_state
    @states_before = states_before if states_before.values.sum.positive?
  end
end
