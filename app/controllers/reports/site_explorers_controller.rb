# encoding: UTF-8

module Reports
  # A report rather than any one engine's page, since a page's state needs
  # them all: Google's and Yandex's say whether it's in search, Bing's fetch
  # what came back, and each engine's clicks show what's at stake.
  class SiteExplorersController < ApplicationController
    LIST_LAYOUT = "site_explorer"
    # So the folder, filter and page picked survive a sort, a period or
    # another page of the list, as a list's other states do.
    Kept = Struct.new(:query)

    def show
      @layout = list_layout
      @period = @layout.period(params)
      @explorer = SiteExplorer.new(
        @period,
        issue: params[:issue],
        folder: params[:folder]
      )
      @sorting = @layout.sorting(params)
      @kept = Kept.new({
        issue: (@explorer.issue unless @explorer.issue == "all"),
        folder: @explorer.folder.path.presence
      }.compact)

      respond_to do |format|
        format.html do
          @pagination = @layout.pagination(LoadedRows.new(sorted(@explorer.listed_pages)), params)
          @selected = @explorer.page(params[:path])
        end
        format.csv do
          name_parts = [
            "site-explorer",
            @explorer.folder.path.tr("/", "-").presence
          ]
          name_parts << @explorer.issue unless @explorer.issue == "all"
          name = name_parts.compact.join("-")
          send_csv @explorer.to_csv(sorted(@explorer.matching_pages)),
                   filename: "#{name}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                   detail: "#{SiteExplorer::ISSUES.fetch(@explorer.issue)} in /#{@explorer.folder.path}, #{@period}"
        end
      end
    end

    private

    def sorted(pages)
      @sorting.sort_rows(pages, tiebreak: ->(page) { page.path }) do |page, column|
        page.sort_value(column)
      end
    end
  end
end
