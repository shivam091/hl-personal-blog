# encoding: UTF-8

class DashboardController < ApplicationController
  include BlogStatsFilters

  NEW_SOURCE_CARDS = %i[bing mixpanel seznam subscribers messages].freeze
  COUNTRY_METRICS = %w[views likes subscribers messages].freeze
  # Shaped like the other list states, so changing the period or country
  # keeps the chosen country metric.
  CountryMetric = Struct.new(:metric) do
    def query
      metric == COUNTRY_METRICS.first ? {} : {by: metric}
    end
  end

  def show
    @layout = DashboardLayout.current
    load_blog_stats(period: @layout.period(params, countries: true))
    load_google_summaries
    load_chart_choices
    load_lifetime_figures
    load_cards
  end

  private

  def load_chart_choices
    @country_metric = CountryMetric.new(params[:by].presence_in(COUNTRY_METRICS) || COUNTRY_METRICS.first)
    # A param per card, as the countries card has "by" for its metric.
    cards = %i[views_and_likes search bing yandex seznam mixpanel country_shares device_shares referrer_shares subscribers messages]
    @card_granularities = cards.index_with do |card|
      since = ChartGranularity::NEW_SOURCES_SINCE if NEW_SOURCE_CARDS.include?(card)
      ChartGranularity.new(
        params,
        period: @period,
        param: :"#{card}_by",
        default: @layout.granularity,
        since: since
      )
    end
    @chart_figures = ChartFigure.for_cards(params, %i[search bing yandex])
  end

  def load_lifetime_figures
    @lifetime_hits = PageView.hit_totals if @layout.shows?(:audience, :devices)
    # Bots have no country, so a country's chart has none to show.
    if @layout.shows?(:audience) && !@stats.country
      @bot_days = PageView.bots_daily(@stats.period)
    end
    @bots_since = PageView.bots_first_day if @bot_days
    @engaged = EngagedViews.new(@stats) if @layout.shows?(:tiles, :audience, :top_pages)
    # Lifetime figures are all there is for devices and referrers until they
    # are dated.
    if @layout.shows?(:devices, :referrers) && !@stats.breakdowns_tracked_since
      @lifetime_views = PageView.only(:devices, :referrers, :devicesByDay, :referrersByDay).to_a
    end
  end

  # Only what a shown card needs, so hiding one also makes the page quicker.
  def load_cards
    @yandex = Yandex::Insights.new(@period, country: @stats.country)
    @mixpanel = Mixpanel::Summary.new(@period, country: @stats.country)
    if @layout.shows?(:funnel)
      @funnel_extras = funnel_extras
      @bing_countries = Bing::UploadedBreakdown.new("countries")
      @previous = BlogStats::METRICS.index_with do |metric|
        @stats.compared_by_country(metric)
      end if @period.compare?
    end
    if @layout.shows?(:inbox)
      @latest_messages = Message.order(created_at: :desc).limit(5).to_a
      @latest_subscribers = NewsletterSubscriber.order(subscribed_at: :desc).limit(5).to_a
    end
    @coverage = IndexCoverage.new
    @bing = Bing::Insights.new(@period)
    @bing_ai = Bing::AiSearch.new(@period)
    @yandex_standing = Yandex::IndexStanding.new
    @seznam_search = Seznam::Visits.new(@period)
    @seznam_assistant = Seznam::AssistantVisits.new(@period)
    @seznam_standing = Seznam::IndexStanding.new
    @content = ContentStats.new(@stats, search: @search, coverage: @coverage)
    @syncs = SyncRequest.freshness if @layout.shows?(:freshness)
    @anomalies = Anomalies.new
    @campaigns = PageView.campaigns_within(@period) if @layout.shows?(:campaigns)
    @published = FeedEntry.published_names(@period) if @layout.shows?(:views_and_likes, :search, :subscribers)
  end
end
