# encoding: UTF-8

module Reports
  class ConsentController < ApplicationController
    include BlogStatsFilters

    def show
      load_blog_stats
      @granularity = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE
      )
      @consent = ConsentStats.new(@period, country: @stats.country)

      respond_to do |format|
        format.html do
          load_page
          load_comparison if @period.compare?
        end
        format.csv do
          send_csv @consent.to_csv,
                   filename: "consent-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "Consent, #{@period}"
        end
      end
    end

    private

    def load_page
      @analytics = Mixpanel::Summary.new(@period, likely_bots: true)
      if @analytics.any?
        @first_party_views = first_party_views
        @analytics_views = analytics_views
        @published = FeedEntry.published_names(@period)
      end
      @health = @consent.banner_health
      # Every day of the period and every country, as the morning check judges single days for the whole site.
      @flag_measures = ConsentDays.new(@period.from..@period.to).measures(@period)
    end

    # The banner is split by country, so its answers can be set against another country's; views aren't, so
    # against another country they are left without an earlier figure.
    def load_comparison
      @previous = @period.previous
      @previous_name = if @period.compare_countries?
        helpers.country_label(@period.compare_country)
      else
        @previous.to_s
      end
      consent_before = ConsentStats.new(
        @previous,
        country: @previous.country || @stats.country
      )
      # Nothing recorded then is a period from before the banner was, not one where nobody saw it.
      @consent_before = consent_before if consent_before.any?
      return if @period.compare_countries?

      # Health is over every country, so it only has an earlier period to be set against.
      @health_before = consent_before.banner_health if @consent_before
      states_before = consent_before.views_by_state
      @states_before = states_before if states_before.values.sum.positive?
      return unless @first_party_views

      @first_party_before, @analytics_before = first_party_views(@previous), analytics_views(@previous)
    end

    # Every country, as Mixpanel's site-wide views aren't cut by one here.
    def first_party_views(within = @period)
      within.from.upto(within.to).zip(@stats.daily(:views, within, country: nil)).to_h
    end

    # Left out on days Mixpanel hasn't synced, which come back nil.
    def analytics_views(within = @period)
      within.from.upto(within.to).zip(@analytics.daily_views(within)).to_h.compact
    end
  end
end
