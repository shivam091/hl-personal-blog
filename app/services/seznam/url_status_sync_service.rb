# encoding: UTF-8

module Seznam
  class UrlStatusSyncService
    extend Callable

    # A refused key fails every page alike, so the run stops instead of
    # asking about the rest.
    MAX_FAILURES = 3
    NOT_FOUND = 404
    PROGRESS_EVERY = 10

    def initialize(options = {})
      options.assert_valid_keys(:client, :progress)
      @client = options.fetch(:client) { ApiClient.new }
      @progress = options[:progress]
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("seznam/url_status") do
        # Asked first, since a site with no data yet answers every page the
        # same way as one Seznam doesn't know.
        next result.errors << "Seznam URL status: #{ApiClient::NOT_READY}" if @client.get("web/documents").blank?

        check_all(SitemapPage.in_sitemap.only(:url).to_a, result)
        ReindexRequest.settle
      rescue ApiClient::Error => e
        result.errors << "Seznam URL status: #{e.message}"
      end
      result.errors << "Seznam URL status: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def check_all(pages, result)
      existing = UrlStatus.all.index_by(&:sitemap_page_id)
      failures = 0
      pages.each.with_index(1) do |page, number|
        save(existing[page.id] || UrlStatus.new(sitemap_page_id: page.id), page, lookup(page.url), result)
        failures = 0
      rescue ApiClient::Error => e
        result.errors << "#{page.url}: #{e.message}"
        failures += 1
        if failures == MAX_FAILURES && number < pages.size
          break result.errors << "Stopped after #{MAX_FAILURES} failures in a row, with #{pages.size - number} left unchecked"
        end
      ensure
        if (number % PROGRESS_EVERY).zero? || number == pages.size
          @progress&.call(number, pages.size)
        end
      end
    end

    def lookup(url)
      @client.get("web/document", url: url) || {}
    rescue ApiClient::Error => e
      raise unless e.status == NOT_FOUND

      {}
    end

    def save(status, page, answer, result)
      crawled_at = ApiClient.parse_time(answer["downloadTimestamp"])
      status.assign_attributes(
        url: page.url,
        state: state(answer, crawled_at),
        title: answer["title"].presence,
        description: answer.dig("meta", "desc").presence,
        last_crawled_at: crawled_at,
        indexed_at: ApiClient.parse_time(answer["indexTimestamp"])
      )
      # The indexer's time when the page is first found in, since that run
      # is the likeliest to have let it in.
      if status.state == "indexed"
        status.first_indexed_at ||= status.indexed_at || Time.current
      end
      # The time of the check changes every run, so judged after it no page
      # would ever count as unchanged.
      outcome = if status.new_record? then :created
      else status.changed? ? :updated : :unchanged
      end
      status.fetched_at = Time.current
      if status.save
        result[outcome] += 1
      else
        result.errors << "#{page.url}: #{status.errors.full_messages.to_sentence}"
      end
    end

    # A page can fail its latest crawl and still be in the index, which is
    # what decides whether readers find it.
    def state(answer, crawled_at)
      if answer["isIndexed"] then "indexed"
      elsif answer["isError"] then "error"
      elsif answer["isRedirect"] then "redirect"
      elsif crawled_at then "crawled"
      else "unknown"
      end
    end
  end
end
