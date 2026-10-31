# encoding: UTF-8

# Nothing is added, edited or deleted here because the sitemap owns the pages,
# and a change made here would only drift from it.
class SitemapPagesController < ApplicationController
  SEARCH_FIELDS = [
    Filtering::Contains.new(
      :q,
      field: :url,
      label: "URL contains",
      placeholder: "e.g. /post/ or css-grid"
    ),
    Filtering::DateRange.new(
      :modified,
      field: :last_modified_at,
      label: "Last modified"
    ),
    Filtering::DateRange.new(
      :removed,
      field: :removed_from_sitemap_at,
      label: "Removed"
    )
  ].freeze
  STATUS_TABS = Filtering::Tabs.new(
    :status,
    field: nil,
    label: "Filter by status",
    choices: {
      "listed" => ["In sitemap", {removed_from_sitemap_at: nil}],
      "removed" => ["Removed", {:removed_from_sitemap_at.ne => nil}],
      "with_images" => [
        "With images",
        -> { {:url.in => SitemapImage.distinct(:page_url)} }
      ]
    }
  )
  LIST_LAYOUT = "sitemap_pages"

  def index
    @layout = list_layout
    @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
    @sorting = @layout.sorting(params, tiebreaker: :url)
    pages = @sorting.apply(@filtering.apply(SitemapPage.all))

    respond_to do |format|
      format.html do
        @pagination = @layout.pagination(pages, params)
        @pages = @pagination.records.to_a
        @image_counts = SitemapImage.counts_by_page(@pages.map(&:url))
        @viewed_paths = PageView.paths_with_views(@pages.map(&:url))
        @tab_counts = @filtering.tab_counts(SitemapPage.all)
      end
      format.csv do
        send_csv SitemapPage.to_csv(pages),
                 filename: "sitemap-pages-#{Date.current.iso8601}.csv"
      end
    end
  end

  def sync
    SyncRequest.enqueue("sitemap")
    redirect_to sitemap_pages_path,
                notice: "Syncing pages from the sitemap in the background. Refresh in a moment to see new and changed pages."
  end
end
