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
      "search_impressions" => "desc",
      "yandex_clicks" => "desc",
      "yandex_impressions" => "desc",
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
      @bing_countries = Bing::UploadedBreakdown.new("countries")
      @mixpanel = Mixpanel::Summary.new(@period, country: @stats.country)
      extras = funnel_extras
      @extras = extras.keys
      @banners = CountryBanners.new(@period)
      @bots = BotTraffic.new(
        @period,
        only: @countries,
        except: @stats.excluded_country
      )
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
          send_csv BlogStats::FunnelRow.to_csv(
                     @rows,
                     ai: @ai,
                     bing: @bing_countries,
                     previous: @previous,
                     banners: @banners,
                     bots: @bots
                   ),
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
      stats = BlogStats.new(@period)
      @filtering = Filtering.new(params, fields: [countries_field(stats)])
      @countries = @filtering.values[:country]
      @stats = if @filtering.excluded_country
        stats.for_country(@filtering.country)
      else
        stats
      end
      @country_gap = @stats.country_gap?(picked: @filtering.searching?)
    end

    def countries_field(stats)
      Filtering::Countries.new(
        :country,
        field: :country,
        label: "Countries",
        blank_label: "All countries",
        choices: stats.countries.to_h do |code|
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
      ai_clicks = @ai.country_clicks if ai
      mixpanel = funnel.any? { |row| !row.mixpanel_views.nil? }
      bing = @bing_countries if @bing_countries.any?
      # Named with its day, as the figures around it are the period's.
      bing_names = if bing
        %w[clicks impressions].map do |figure|
          "Bing #{figure}, uploaded #{helpers.l(bing.day)}"
        end
      end
      names = [
        "Likes",
        "Subscribers",
        "Messages",
        *(["Google clicks", "Google impressions"] if search),
        *bing_names,
        *(["Yandex clicks", "Yandex impressions"] if yandex),
        *("Google AI impressions" if ai),
        *("Google AI clicks" if ai_clicks),
        *("Mixpanel views" if mixpanel)
      ]
      details = Hash.new(names.map { |name| [name, 0] })
      rows = funnel.index_by(&:country)
      # Otherwise a country the blog was only seen from in search would read as
      # having no figures there either.
      (rows.keys | [search, yandex, bing&.figures, ai].compact.flat_map(&:keys)).each do |code|
        next if code.blank? || !CountryCodes.covers?(@stats.country, code)

        row = rows[code]
        figures = [row&.likes.to_i, row&.subscribers.to_i, row&.messages.to_i]
        if search
          figures.push(search[code]&.clicks.to_i, search[code]&.impressions.to_i)
        end
        figures.push(bing.clicks(code), bing.impressions(code)) if bing
        if yandex
          figures.push(yandex[code]&.clicks.to_i, yandex[code]&.impressions.to_i)
        end
        figures << ai.fetch(code, 0) if ai
        figures << ai_clicks.fetch(code, 0) if ai_clicks
        figures << row&.mixpanel_views.to_i if mixpanel
        details[code] = names.zip(figures)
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
        before = @search.countries(@period.previous)
        previous[:search_clicks] = before.transform_values(&:clicks)
        previous[:search_impressions] = before.transform_values(&:impressions)
      end
      if extras.key?(:yandex_clicks) && @yandex.previous_synced?
        before = @yandex.countries(@period.previous)
        previous[:yandex_clicks] = before.transform_values(&:clicks)
        previous[:yandex_impressions] = before.transform_values(&:impressions)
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
