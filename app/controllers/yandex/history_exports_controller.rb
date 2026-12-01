# encoding: UTF-8

module Yandex
  # Yandex's usual reports go back two weeks; an extended export goes back
  # much further, for the pages it's asked about.
  class HistoryExportsController < ApplicationController
    def index
      @range = HistoryRange.new(
        to: HistoryExport.newest_day,
        pages: (shown_pages if params[:fill] == "shown")
      )
      load_page
    end

    def create
      @range = HistoryRange.new(params.expect(yandex_history_range: %i[from to pages]))
      return refuse unless @range.valid?

      spent = 0
      held = SyncLock.hold("yandex/history") do
        spent = HistoryRequestService.new.ask(@range.paths, @range.days)
      end
      redirect_to yandex_history_exports_path,
                  status: :see_other,
                  **outcome(held, spent)
    rescue ApiClient::Error => e
      @range.errors.add(:base, e.message)
      refuse
    end

    def sync
      SyncRequest.enqueue("yandex_history")
      redirect_to yandex_history_exports_path,
                  notice: "Collecting the exports that are ready in the background. Refresh in a moment to see."
    end

    private

    def outcome(held, spent)
      unless held
        return {alert: "A sync of older data is running. Try again in a moment."}
      end
      if spent.zero?
        return {alert: "Nothing was asked for: today's free requests are used up, or Yandex has none of those days."}
      end

      {notice: "Asked Yandex for older data, using #{helpers.pluralize(spent, "request")}" \
        "#{" of the #{@range.size} needed; ask for the rest tomorrow" if spent < @range.size}. It usually takes 20 minutes to 2 hours."}
    end

    def refuse
      load_page
      render :index, status: :unprocessable_content
    end

    def load_page
      @exports = HistoryExport.order(requested_at: :desc).limit(50).to_a
      @quota = HistoryRequestService.quota
    end

    def shown_pages
      Stat.pages.distinct(:page_path).compact.sort.join("\n")
    end
  end
end
