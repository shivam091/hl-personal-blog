# encoding: UTF-8

module Bing
  # Over every day Bing keeps, since it answers these a query at a time and
  # takes no range, so there's no period to choose.
  class QueriesController < ApplicationController
    def show
      @traffic = QueryTrafficStat.grouped_totals
      @query_pages = QueryPageStat.only(:query, :page, :clicks, :impressions).to_a
        .group_by { |stat| [stat.query, stat.page] }
        .map { |(query, page), stats| [query, page, stats.sum(&:clicks), stats.sum(&:impressions)] }
        .sort_by { |query, page, clicks, impressions| [-impressions, -clicks, query, page] }
      @keywords = KeywordStat.latest_weeks
      @asked = Stat.top(:query, limit: KeywordSyncService::MAX_KEYWORDS)
    end

    # Keyword volume rides along, as it asks after the same queries.
    def sync
      SyncRequest.enqueue("bing_query_details")
      SyncRequest.enqueue("bing_keywords")
      redirect_to bing_queries_path,
        notice: "Syncing query details and keyword volume from Bing Webmaster Tools in the background. " \
                "They're asked a query at a time, so give it a few minutes."
    end
  end
end
