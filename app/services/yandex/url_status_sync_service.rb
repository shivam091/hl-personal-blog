# encoding: UTF-8

module Yandex
  # Whole lists rather than a page at a time, so every page in the sitemap
  # costs a handful of calls and is up to date after each run.
  class UrlStatusSyncService
    # The most Yandex gives at a time.
    PAGE_SIZE = 100
    REMOVED = "REMOVED_FROM_SEARCH"

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:client)
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/url_status") do
        # All three before anything is saved: with one missing, a page in it
        # would be stored as unknown to Yandex.
        in_search = samples("search-urls/in-search/samples").index_by { |sample| key_of(sample["url"]) }
        events = latest(samples("search-urls/events/samples"), "event_date")
        crawled = latest(samples("indexing/samples"), "access_date")

        existing = UrlStatus.all.index_by(&:sitemap_page_id)
        SitemapPage.in_sitemap.only(:url).each do |page|
          key = key_of(page.url)
          status = existing[page.id] || UrlStatus.new(sitemap_page_id: page.id)
          save(status, page, attributes(in_search[key], events[key], crawled[key]), result)
        end
      rescue ApiClient::Error => e
        result.errors << "Yandex URL status: #{e.message}"
      end
      result.errors << "Yandex URL status: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def samples(path)
      found = []
      loop do
        answer = @client.get(path, offset: found.size, limit: PAGE_SIZE)
        batch = Array(answer["samples"])
        found.concat(batch)
        return found if batch.empty? || found.size >= answer["count"].to_i
      end
    end

    # A page can come and go more than once; only the last says how it is.
    def latest(samples, time)
      samples.group_by { |sample| key_of(sample["url"]) }
        .transform_values { |found| found.max_by { |sample| ApiClient.parse_time(sample[time]) || Time.at(0) } }
    end

    # The list of pages in search wins over the events, as it's how things
    # stand now.
    def attributes(in_search, event, crawl)
      removed = event if in_search.nil? && event && event["event"] == REMOVED
      state = if in_search then "in_search"
      elsif removed then "excluded"
      elsif crawl then "crawled"
      else "unknown"
      end
      crawls = [in_search&.[]("last_access"), event&.[]("last_access"), crawl&.[]("access_date")]
      {
        state: state,
        title: (in_search || event)&.[]("title").presence,
        http_status: crawl&.[]("http_code") || removed&.[]("bad_http_status"),
        last_crawled_at: crawls.filter_map { |time| ApiClient.parse_time(time) }.max&.floor(3),
        event_at: ApiClient.parse_time(event&.[]("event_date"))&.floor(3),
        excluded_reason: removed&.[]("excluded_url_status"),
        target_url: removed&.[]("target_url")
      }
    end

    def save(status, page, attributes, result)
      status.assign_attributes(url: page.url, **attributes)
      # Judged before the time of the check, which changes every run.
      outcome = if status.new_record? then :created
      else status.changed? ? :updated : :unchanged
      end
      status.fetched_at = Time.current
      status.save ? result[outcome] += 1 : result.errors << "#{page.url}: #{status.errors.full_messages.to_sentence}"
    end

    # Yandex and the sitemap can differ in scheme or trailing slash over the
    # same page.
    def key_of(url)
      uri = URI.parse(url.to_s)
      [uri.host&.downcase, uri.path.to_s.chomp("/"), uri.query]
    rescue URI::InvalidURIError
      [url]
    end
  end
end
