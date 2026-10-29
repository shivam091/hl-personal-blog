# encoding: UTF-8

class PageLikesController < ApplicationController
  include ListPeriodCounts

  SEARCH_FIELDS = [
    Filtering::Contains.new(
      :q,
      field: :url,
      label: "URL contains",
      placeholder: "e.g. /post/ or css-grid"
    ),
    Filtering::DateRange.new(:liked, field: :updated_at, label: "Last liked")
  ].freeze
  SORT_COLUMNS = {
    "like_count" => "desc",
    "url" => "asc",
    "updated_at" => "desc",
    "created_at" => "desc"
  }.freeze

  def index
    load_list_period
    respond_to do |format|
      format.html do
        page_likes = filtered_page_likes
        @pagination = Pagination.new(page_likes, params)
        # Over every matching page rather than the visible one, so it holds however the list is paged.
        matching = page_likes.to_a
        @total_likes = matching.sum do |page_like|
          helpers.like_count(page_like, @period).to_i
        end
        @likers = PageLikeSeen.likers_of(matching.map(&:slug), (@period unless @period.all_time?))
        @previous_likes = previous_likes(matching) if @period.compare?
        @page_likes = @pagination.records
      end
      format.csv do
        send_csv PageLike.to_csv(filtered_page_likes, period: (@period unless @period.all_time?)),
                 filename: export_filename("page-likes")
      end
    end
  end

  def show
    @page_like = PageLike.find(params[:id])
  end

  private

  # Nil when the period compared with ends before the pages' first like, so
  # a first span doesn't read as all new.
  def previous_likes(page_likes)
    previous = @period.previous
    first_day = page_likes.flat_map { |page_like| page_like.likes_by_day.keys }.min
    return if first_day.nil? || previous.to.iso8601 < first_day

    page_likes.sum { |page_like| page_like.likes_within(previous) }
  end

  def filtered_page_likes
    @filtering = Filtering.new(params, fields: SEARCH_FIELDS)
    # _id is the slug, so it's unique and keeps ties stable across pages.
    @sorting = Sorting.new(params, columns: SORT_COLUMNS, tiebreaker: :_id)
    scope = @filtering.apply(PageLike.all)
    return @sorting.apply(scope) if @period.all_time?

    sorted_within(scope, counted: "like_count") do |page_like|
      page_like.likes_within(@period)
    end
  end
end
