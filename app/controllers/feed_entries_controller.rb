# encoding: UTF-8

# No adding, editing or deleting here because the feed owns the content;
# changes come in by syncing.
class FeedEntriesController < ApplicationController
  SEARCH_FIELDS = [
    Filtering::Contains.new(
      :q,
      field: :name,
      label: "Title contains",
      placeholder: "e.g. z-index or canvas"
    ),
    # Not `url`: it would clash with url_for's own options.
    Filtering::Contains.new(
      :link,
      field: :_id,
      label: "URL contains",
      placeholder: "e.g. /tutorial/"
    ),
    Filtering::Reference.new(:tag, field: :tag_ids, label: "Tag", model: Tag),
    Filtering::Reference.new(
      :category,
      field: :category_ids,
      label: "Category",
      model: Category
    ),
    Filtering::DateRange.new(
      :published,
      field: :published_at,
      label: "Published"
    ),
    Filtering::DateRange.new(
      :updated,
      field: :last_modified_at,
      label: "Updated"
    )
  ].freeze
  TYPE_TABS = Filtering::Tabs.new(
    :type,
    field: :type,
    label: "Filter by type",
    choices: {
      "post" => ["Posts", "post"],
      "tutorial" => ["Tutorials", "tutorial"],
      "snippet" => ["Snippets", "snippet"],
      "series" => ["Series", "series"],
      "project" => ["Projects", "project"],
      "goodie" => ["Goodies", "goodie"]
    }
  )
  SORT_COLUMNS = {
    "published_at" => "desc",
    "last_modified_at" => "desc",
    "name" => "asc",
    "type" => "asc"
  }.freeze

  before_action :set_feed_entry, only: %i[show]

  def index
    @filtering = Filtering.new(params, fields: SEARCH_FIELDS, tabs: TYPE_TABS)
    # Not the default _id: it aliases url, and ordering by both collapses
    # into one key that loses the chosen direction.
    @sorting = Sorting.new(params, columns: SORT_COLUMNS, tiebreaker: :url)
    entries = @sorting.apply(@filtering.apply(FeedEntry.all))

    respond_to do |format|
      format.html do
        @pagination = Pagination.new(entries, params)
        @feed_entries = @pagination.records.includes(:tags, :categories)
        @tab_counts = @filtering.tab_counts(FeedEntry.all)
      end
      format.csv do
        send_csv FeedEntry.to_csv(entries),
                 filename: "feed-entries-#{Date.current.iso8601}.csv"
      end
    end
  end

  def show
  end

  def sync
    SyncRequest.enqueue("feed")
    redirect_to feed_entries_path,
                notice: "Syncing from the Atom feed in the background. Refresh in a moment to see new and updated entries."
  end

  private

  def set_feed_entry
    @feed_entry = FeedEntry.find(params[:id])
  end
end
