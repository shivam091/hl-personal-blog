# encoding: UTF-8

class PageViewsController < ApplicationController
  include ListPeriodCounts

  SEARCH_FIELDS = [
    Filtering::Contains.new(
      :q,
      field: :url,
      label: "URL contains",
      placeholder: "e.g. /post/ or css-grid"
    ),
    Filtering::FeedEntries.new,
    # All time, so a page bots only hit outside the period is still found.
    Filtering::Condition.new(
      :bots,
      label: "Bot hits",
      conditions: {
        "any" => ["Hit by bots", {"botsByDay" => {"$nin" => [nil, {}]}}],
        "none" => ["No bot hits", {"botsByDay" => {"$in" => [nil, {}]}}]
      }
    ),
    Filtering::DateRange.new(
      :updated,
      field: :updated_at,
      label: "Last updated"
    )
  ].freeze
  SORT_COLUMNS = {
    "visitor_count" => "desc",
    "unique_visitor_count" => "desc",
    "engaged_count" => "desc",
    "bot_count" => "desc",
    "url" => "asc",
    "updated_at" => "desc"
  }.freeze

  def index
    load_list_period
    respond_to do |format|
      format.html do
        page_views = filtered_page_views
        @pagination = Pagination.new(page_views, params)
        @page_views = @pagination.records
        # Loaded once, as the map and both totals each go over every page.
        matching = page_views.to_a
        @country_views = country_views(matching)
        # Over every matching page rather than the visible one, so it holds however the list is paged.
        @totals = matching.map do |page_view|
          helpers.visitor_counts(page_view, @period)
        end.transpose.map { |counts| counts.sum(&:to_i) if counts.any? }
        @previous_totals = previous_totals(matching) if @period.compare?
      end
      format.csv do
        send_csv PageView.to_csv(filtered_page_views, period: (@period unless @period.all_time?)),
                 filename: export_filename("page-views")
      end
    end
  end

  def show
    @page_view = PageView.find(params[:id])
    @period = Period.new(params)
    @granularity = ChartGranularity.new(params, period: @period)
    @page_like = PageLike.where(_id: @page_view.slug).first
    @search = Google::SearchConsole::Summary.new(@period)
    @mixpanel = Mixpanel::Summary.new(@period)
    @mixpanel_page = MixpanelPage.new(@page_view.slug, @period)
    @ai = Google::SearchConsole::GenerativeAiSummary.new(@period)
    @assistants = Mixpanel::AiAssistants.new(@period)
    # Stored as full URLs, so they're matched on the path whatever the host.
    same_path = /\Ahttps?:\/\/[^\/]+#{Regexp.escape(@page_view.slug == "/" ? "" : @page_view.slug)}\/?\z/
    @feed_entry = FeedEntry.where(_id: same_path).first
    @sitemap_page = SitemapPage.where(url: same_path).first
    @bing = Bing::Insights.new(@period)
    @bing_ai = Bing::AiSearch.new(@period)
    @bing_url_info = Bing::UrlInfo.where(sitemap_page_id: @sitemap_page.id).first if @sitemap_page
    @yandex = Yandex::Insights.new(@period)
    @yandex_url_status = Yandex::UrlStatus.where(sitemap_page_id: @sitemap_page.id).first if @sitemap_page
    @page_speed = Google::PageSpeed::Result.where(url: same_path).index_by(&:strategy)
    @launch_curve = LaunchCurve.new(@page_view, @feed_entry) if @feed_entry
    @bots = BotTraffic.new(@period, page_views: [@page_view])
    @page_consent = PageConsent.new(@page_view, @period)
    @like_rates = {
      "This page" => like_rate(@page_like&.like_count.to_i, @page_view.visitor_count),
      "Site average" => like_rate(PageLike.sum(:likeCount), PageView.hit_totals[:humans])
    }
  end

  private

  # Per 100 views, since a share of one view in hundreds reads as nothing.
  # Withheld below the views a rate needs, as everywhere else.
  def like_rate(likes, views)
    (likes * 100.0 / views).round(2) if views >= BlogStats::MIN_VIEWS_FOR_RATE
  end

  # Over every matching page rather than the visible one, so the totals hold
  # however the list is paged.
  def country_views(page_views)
    page_views.each_with_object(Hash.new(0)) do |page_view, totals|
      view_countries(page_view).each do |country, count|
        totals[country] += count.to_i
      end
    end
  end

  # Views, engaged views and bot hits, as a span has no unique visitors. Nil when the period
  # compared with ends before the pages' first counted day, so a first span
  # doesn't read as all new; the other two began on later days of their own.
  def previous_totals(page_views)
    previous = @period.previous
    first_day = page_views.flat_map { |page_view| page_view.views_by_day.keys }.min
    return if first_day.nil? || previous.to.iso8601 < first_day

    [page_views.sum { |page_view| page_view.views_within(previous) },
      (page_views.sum { |page_view| page_view.engaged_within(previous) } if engaged_counted?(previous)),
      (page_views.sum { |page_view| page_view.bots_within(previous) } if bots_counted?(previous))]
  end

  # From its first day on, since a change against a partly counted span would
  # read as growth.
  def engaged_counted?(within)
    helpers.engaged_views_since&.then { |day| within.from >= day }
  end

  def bots_counted?(within)
    PageView.bots_first_day&.then { |day| within.to >= day }
  end

  def view_countries(page_view)
    if @period.all_time?
      page_view.countries
    else
      page_view.countries_within(@period)
    end
  end

  def filtered_page_views
    @filtering = Filtering.new(params, fields: SEARCH_FIELDS)
    # _id is the slug, so it's unique and keeps ties stable across pages.
    # Visitors aren't counted by day, so a span can't be sorted by them.
    @sorting = Sorting.new(
      params,
      columns: @period.all_time? ? SORT_COLUMNS : SORT_COLUMNS.except("unique_visitor_count"),
      tiebreaker: :_id
    )
    scope = @filtering.apply(PageView.all)
    # Bots and engaged views are only stored by day, so the database has no total to sort by.
    return sorted_within(scope, counted: []) if @period.all_time? && %w[engaged_count bot_count].include?(@sorting.column)
    return @sorting.apply(scope) if @period.all_time?

    sorted_within(scope, counted: %w[visitor_count engaged_count bot_count]) do |page_view, column|
      case column
      when "bot_count" then page_view.bots_within(@period)
      when "engaged_count" then page_view.engaged_within(@period)
      else page_view.views_within(@period)
      end
    end
  end
end
