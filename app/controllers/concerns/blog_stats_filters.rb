# encoding: UTF-8

# Pages answering the same question for a chosen period and country read
# both from the URL the same way, so a link between them keeps the selection.
module BlogStatsFilters
  extend ActiveSupport::Concern

  private

  def load_blog_stats(period: Period.new(params, countries: true))
    @period = period
    stats = BlogStats.new(@period)
    @filtering = Filtering.new(params, fields: [country_field(stats)])
    @stats = stats.for_country(@filtering.country)
  end

  def load_google_summaries
    @search = Google::SearchConsole::Summary.new(
      @period,
      country: @stats.country
    )
    @ai = Google::SearchConsole::GenerativeAiSummary.new(@period)
    @recaptcha = Google::Recaptcha::Summary.new(@period)
  end

  # Only once each source has synced, so an unsynced one doesn't read as
  # every country getting nothing from it.
  def funnel_extras
    search = @search.countries if @search.any?
    yandex = @yandex.countries if @yandex.any?
    {
      search_clicks: search&.transform_values(&:clicks),
      search_impressions: search&.transform_values(&:impressions),
      # Bing's come with no dates, so they can't be among the period's figures.
      yandex_clicks: yandex&.transform_values(&:clicks),
      yandex_impressions: yandex&.transform_values(&:impressions),
      mixpanel_views: (@mixpanel.countries if @mixpanel.any?)
    }.compact
  end

  # A country named in the URL is offered even with no records, so the filter
  # isn't dropped for it.
  def country_field(stats)
    named = [params[:country], params[Filtering::CountryExclusion::PARAM]]
              .map { |code| code.to_s.upcase }
              .grep(/\A[A-Z]{2}\z/)
    codes = (stats.countries | named).sort
    Filtering::Country.new(
      :country,
      field: :country,
      label: "Country",
      blank_label: "All countries",
      choices: codes.to_h { |code| [code, helpers.country_label(code)] }
    )
  end
end
