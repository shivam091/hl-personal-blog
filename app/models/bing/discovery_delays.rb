# encoding: UTF-8

module Bing
  # From discovery rather than the first crawl, as Bing gives only the date it
  # last crawled a page.
  class DiscoveryDelays
    include PublishingDelays

    # An entry from before the blog's new address was already old when Bing
    # could first find it there, so its delay would be the move's.
    SINCE = ChartGranularity::NEW_SOURCES_SINCE

    def days
      @days ||= discovered.filter_map do |url, discovered_at|
        delay = (discovered_at.to_date - published.fetch(url).to_date).to_i
        # Found before publishing, the URL was another page's.
        delay unless delay.negative?
      end
    end

    # Without these a chart of the found ones alone would make Bing look
    # quicker than it is.
    def undiscovered
      published.size - discovered.size
    end

    private

    def published
      @published ||= FeedEntry.where(:published_at.gte => SINCE.in_time_zone).only(:_id, :published_at).to_h do |entry|
        [entry.url, entry.published_at]
      end
    end

    def discovered
      @discovered ||= UrlInfo.where(:url.in => published.keys, :discovered_at.ne => nil).only(:url, :discovered_at).to_h do |info|
        [info.url, info.discovered_at]
      end
    end
  end
end
