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

  # Straight away rather than in a later batch, so a page just published or
  # fixed can be checked while it's being worked on.
  def inspect_url
    page = SitemapPage.find(params[:id])
    result = Google::SearchConsole::UrlInspectionSyncService.new.inspect_now(page)
    if result.errors.any?
      redirect_back_or_to google_search_console_url_inspections_path,
                          alert: "Couldn't inspect #{page}: #{result.errors.to_sentence}",
                          status: :see_other
    else
      redirect_to google_search_console_url_inspection_path(page.reload.url_inspection),
                  notice: "Inspected #{page} just now.",
                  status: :see_other
    end
  end

  # Only remembered, since the request itself is made in Search Console:
  # Google offers no API for it, and resubmitting the sitemap instead is a
  # far weaker nudge. Google can take days to index a page, so the mark is
  # what puts it first in the daily inspections until it's found.
  def request_indexing
    page = SitemapPage.find(params[:id])
    if page.url_inspection&.indexed?
      redirect_back_or_to google_search_console_url_inspections_path,
                          notice: "#{page} is already indexed.",
                          status: :see_other and return
    end

    (page.index_request || page.build_index_request).update!(requested_at: Time.current)
    redirect_back_or_to google_search_console_url_inspections_path,
                        status: :see_other,
                        notice: "Marked #{page} as requested in Search Console. It's marked indexed once an inspection finds it in Google."
  end

  def sync
    SyncRequest.enqueue("sitemap")
    redirect_to sitemap_pages_path,
                notice: "Syncing pages from the sitemap in the background. Refresh in a moment to see new and changed pages."
  end
end
