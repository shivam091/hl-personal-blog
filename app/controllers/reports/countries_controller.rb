# encoding: UTF-8

module Reports
  class CountriesController < ApplicationController
    include BlogStatsFilters

    SORT_COLUMNS = {
      "views" => "desc",
      "likes" => "desc",
      "like_rate" => "desc",
      "subscribers" => "desc",
      "subscriber_rate" => "desc",
      "messages" => "desc",
      "search_clicks" => "desc",
      "yandex_clicks" => "desc",
      "mixpanel_views" => "desc",
      "banners" => "desc",
      "accept_rate" => "desc",
      "bots" => "desc",
      "country" => "asc"
    }.freeze

    def index
      load_blog_stats
      load_google_summaries
      @yandex = Yandex::Insights.new(@period)
      @mixpanel = Mixpanel::Summary.new(@period, country: @stats.country)
      extras = funnel_extras
      @extras = extras.keys
      @banners = CountryBanners.new(@period)
      @bots = BotTraffic.new(@period, only: @countries)
      @sorting = Sorting.new(
        params,
        columns: SORT_COLUMNS,
        tiebreaker: :country
      )
      @shares_by = ChartGranularity.new(
        params,
        period: @period,
        param: :country_shares_by
      )
      funnel = @stats.funnel(extras)
      @rows = sorted(funnel.select { |row| picked?(row.country) })
      @map_details = map_details(funnel)
      @previous = previous_figures(extras) if @period.compare?

      respond_to do |format|
        format.html do
          @pages = PagesByCountry.new(
            @stats,
            search: @search,
            yandex: @yandex,
            mixpanel: @mixpanel,
            only: @countries,
            all: params[:pages] == "all"
          )
        end
        format.csv do
          send_csv BlogStats::FunnelRow.to_csv(@rows, ai: @ai, previous: @previous, banners: @banners, bots: @bots),
                   filename: "countries-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "Countries, #{@period}"
        end
      end
    end

    private

    # Several countries can be picked here, to read them side by side. Only
    # the table narrows: the map and shares stay every country's, since a
    # country left out would read as having none.
    def load_blog_stats
      @period = Period.new(params, countries: true)
      @stats = BlogStats.new(@period)
      # Upcased, so a lowercase code in a typed URL still ticks its box.
      @filtering = Filtering.new(
        {country: Array(params[:country]).map { |code| code.to_s.upcase }},
        fields: [countries_field]
      )
      @countries = @filtering.values[:country]
      @country_gap = @countries.present? && @stats.country_gap?(picked: true)
    end

    def countries_field
      Filtering::MultiSelect.new(
        :country,
        field: :country,
        label: "Countries",
        blank_label: "All countries",
        choices: @stats.countries.to_h do |code|
          [code, helpers.country_label(code)]
        end
      )
    end

    def picked?(code)
      @countries.nil? || @countries.include?(code)
    end

    # A source that hasn't synced is left out rather than shown as nothing.
    # Countries with no activity are absent from the funnel, so they read as zero
    # rather than as having fewer figures than the rest.
    def map_details(funnel)
      search = @search.countries if @search.any?
      yandex = @yandex.countries if @yandex.any?
      ai = @ai.countries if @ai&.covered
      mixpanel = funnel.any? { |row| !row.mixpanel_views.nil? }
      names = ["Likes", "Subscribers", "Messages", *(["Google clicks", "Google impressions"] if search), *(["Yandex clicks", "Yandex impressions"] if yandex), *("AI impressions" if ai), *("Mixpanel views" if mixpanel)]
      details = Hash.new(names.map { |name| [name, 0] })
      funnel.each do |row|
        figures = [["Likes", row.likes], ["Subscribers", row.subscribers], ["Messages", row.messages]]
        {"Google" => search, "Yandex" => yandex}.compact.each do |name, countries|
          found = countries[row.country]
          figures += [["#{name} clicks", found&.clicks.to_i], ["#{name} impressions", found&.impressions.to_i]]
        end
        figures << ["AI impressions", ai.fetch(row.country, 0)] if ai
        figures << ["Mixpanel views", row.mixpanel_views.to_i] unless row.mixpanel_views.nil?
        details[row.country] = figures
      end
      details
    end

    # Search's and Mixpanel's figures aren't split by the country being
    # compared with, and an unsynced earlier period would read as every
    # country being new.
    def previous_figures(extras)
      previous = BlogStats::METRICS.index_with do |metric|
        @stats.compared_by_country(metric)
      end
      return previous if @period.compare_countries?

      if extras.key?(:search_clicks) && @search.previous_synced?
        previous[:search_clicks] = @search.countries(@period.previous).transform_values(&:clicks)
      end
      if extras.key?(:yandex_clicks) && @yandex.previous_synced?
        previous[:yandex_clicks] = @yandex.countries(@period.previous).transform_values(&:clicks)
      end
      if extras.key?(:mixpanel_views) && @mixpanel.previous?
        previous[:mixpanel_views] = @mixpanel.countries(@period.previous)
      end
      previous
    end

    # Rows without a rate (too few views) sort last either way, so a noisy
    # 100% never tops the list.
    def sorted(rows)
      value = sort_value
      @sorting.sort_rows(rows, tiebreak: :country.to_proc) { |row| value.(row) }
    end

    # The banner's and the bots' figures aren't part of the funnel, so its rows don't carry them.
    def sort_value
      case @sorting.column
      when "banners" then ->(row) { @banners.shown(row.country) }
      when "accept_rate" then ->(row) { @banners.acceptance_rate(row.country) }
      when "bots" then ->(row) { @bots.countries.fetch(row.country, 0) }
      else ->(row) { row.public_send(@sorting.column) }
      end
    end
  end
end
