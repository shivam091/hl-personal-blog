# encoding: UTF-8

module Brave
  # Brave can't be asked whether it has a page, and a site: search alone stops
  # at 200 results, so each page is searched for by the words of its address.
  class IndexSyncService
    # A run cut short is carried on by the next, not paid for again.
    FRESH_FOR = 7.days
    # By then it's Brave that isn't answering rather than the pages.
    MAX_FAILURES = 3
    # Brave refuses a query over 75 words or 600 characters.
    MAX_WORDS = 50
    MAX_QUERY = 500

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
      @result = SyncResult.empty
      problem = @client.setup_problem
      return @result.tap { @result.errors << problem } if problem

      synced = SyncLock.hold("brave/index") { check_pages }
      @result.errors << "Brave index: another sync is already running, so this one was skipped" unless synced
      @result
    end

    private

    def check_pages
      @statuses = PageStatus.all.index_by(&:sitemap_page_id)
      @pages = SitemapPage.in_sitemap.only(:url).index_by { |page| key_of(page.url) }
      @outcomes = {}
      @waiting = waiting
      left = Quota.current.left
      failures = 0
      while (key, page = @waiting.first)
        break @result.errors << out_of_searches if left <= 0

        @waiting.delete(key)
        begin
          found = @client.search(query_for(page.url)).map { |url| key_of(url) }.uniq
          left -= 1
          failures = 0
          save(page, false) unless found.include?(key)
          save_found(found)
        rescue ApiClient::Error => e
          break @result.errors << "Brave index: #{e.message}" if e.final?

          @result.errors << "#{page.url}: #{e.message}"
          failures += 1
          break @result.errors << "Stopped after #{MAX_FAILURES} failures in a row, with #{@waiting.size} #{"page".pluralize(@waiting.size)} unchecked" if failures == MAX_FAILURES
        end
      end
      @outcomes.each_value { |outcome| @result[outcome] += 1 }
    end

    def waiting
      @pages.reject { |_, page| (checked = @statuses[page.id]&.checked_at) && checked > FRESH_FOR.ago }
        .sort_by { |_, page| [@statuses[page.id]&.checked_at.to_f, page.url] }.to_h
    end

    # Every page a search turns up is settled by it, which saves a search each.
    def save_found(keys)
      keys.each do |key|
        page = @pages[key]
        next unless page

        @waiting.delete(key)
        save(page, true)
      end
    end

    # Judged against how the page stood before the run, as a later search can
    # find one an earlier search missed.
    def save(page, found)
      before = @statuses[page.id]&.found
      @outcomes[page.id] = if before.nil? then :created
      else before == found ? :unchanged : :updated
      end
      PageStatus.record(page, found: found, checked_at: Time.current)
    end

    def out_of_searches
      "Brave index: this month's searches are used up, leaving #{@waiting.size} #{"page".pluralize(@waiting.size)} unchecked. Sync again after #{I18n.l(Quota.current.renews_at)}."
    end

    def query_for(url)
      words = URI.decode_uri_component(URI.parse(url).path).scan(/[[:alnum:]]+/).first(MAX_WORDS)
      ["site:#{Blog.host}", *words].join(" ").truncate(MAX_QUERY, separator: " ", omission: "")
    end

    # Brave and the sitemap can differ in scheme or trailing slash over the
    # same page.
    def key_of(url)
      uri = URI.parse(url.to_s)
      [uri.host&.downcase, uri.path.to_s.chomp("/"), uri.query]
    rescue URI::InvalidURIError
      [url]
    end
  end
end
