# encoding: UTF-8

# Nothing is added, edited or deleted here because the sitemap owns the images,
# and a change made here would only drift from it.
class SitemapImagesController < ApplicationController
  # Not `page`: it would clash with the list's own paging.
  PAGE_FIELD = Filtering::Match.new(
    :on,
    field: :page_url,
    label: "Page URL",
    placeholder: "e.g. /snippet/"
  )
  SEARCH_FIELDS = [
    Filtering::Contains.new(
      :q,
      field: :url,
      label: "Image URL contains",
      placeholder: "e.g. cover or .webp"
    ),
    PAGE_FIELD,
    Filtering::DateRange.new(
      :modified,
      field: :last_modified_at,
      label: "Last modified"
    )
  ].freeze
  # An image outlives its page here, so one left behind would otherwise look
  # current.
  STATUS_TABS = Filtering::Tabs.new(
    :status,
    field: nil,
    label: "Filter by page",
    choices: {
      "listed" => [
        "Page in sitemap",
        -> { {:page_url.in => SitemapPage.in_sitemap.pluck(:url)} }
      ],
      "removed" => [
        "Page removed",
        -> { {:page_url.in => SitemapPage.removed_from_sitemap.pluck(:url)} }
      ]
    }
  )
  LIST_LAYOUT = "sitemap_images"

  def index
    @layout = list_layout
    @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
    @sorting = @layout.sorting(params, tiebreaker: :url)
    images = @sorting.apply(@filtering.apply(SitemapImage.all))

    respond_to do |format|
      format.html do
        @pagination = @layout.pagination(images, params)
        @images = @pagination.records.to_a
        @viewed_paths = PageView.paths_with_views(@images.map(&:page_url))
        @tab_counts = @filtering.tab_counts(SitemapImage.all)
      end
      format.csv do
        send_csv SitemapImage.to_csv(images),
                 filename: "sitemap-images-#{Date.current.iso8601}.csv"
      end
    end
  end
end
