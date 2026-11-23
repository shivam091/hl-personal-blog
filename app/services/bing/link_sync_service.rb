# encoding: UTF-8

module Bing
  # Bing gives inbound links only as they stand now, so each run keeps the
  # day's copy, and the days add up to show links won and lost.
  class LinkSyncService
    # Bing pages both lists; a cap keeps a site with many links from
    # spending the run on them.
    MAX_PAGES = 10
    # Ten calls a minute, since Bing answered ThrottleHost after about 18
    # back to back.
    PAUSE = 6
    THROTTLED = "Bing inbound links: Bing is throttling calls, so the links wait for the next run"

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:site, :client, :date, :pause)
      @site = options.fetch(:site) { ApiClient.site_url }
      @client = options.fetch(:client) { ApiClient.new }
      @date = options.fetch(:date) { Date.current }
      @pause = options.fetch(:pause, PAUSE)
      @calls = 0
    end

    def call
      result = SyncResult.empty
      return result.tap { result.errors << ApiClient::NOT_CONFIGURED } unless @client.configured?
      return result.tap { result.errors << "No Bing site configured (credentials blog.url or bing.site_url)" } if @site.blank?

      synced = SyncLock.hold("bing/links") do
        counts = link_counts
        LinkCount.snapshot(counts, result, date: @date)
        # Read whole before any is stored, so a run cut short doesn't leave
        # the day looking as if links were lost.
        links = counts.select { |row| row[:count].positive? }.flat_map { |row| links_to(row[:url]) }
        InboundLink.snapshot(links, result, date: @date)
      end
      result.errors << "Bing inbound links: another sync is already running, so this one was skipped" unless synced
      result
    rescue ApiClient::Error => e
      result.errors << (e.throttled? ? THROTTLED : "Bing inbound links: #{e.message}")
      result
    end

    private

    def link_counts
      paged("GetLinkCounts", siteUrl: @site) { |answer| answer["Links"] }.filter_map do |entry|
        {url: entry["Url"], count: entry["Count"].to_i} if entry["Url"].present?
      end
    end

    def links_to(url)
      paged("GetUrlLinks", siteUrl: @site, link: url) { |answer| answer["Details"] }.filter_map do |entry|
        {target_url: url, source_url: entry["Url"], anchor_text: entry["AnchorText"].to_s.squish} if entry["Url"].present?
      end.uniq
    end

    # Pages are numbered from 0, as Bing's own example reads them.
    def paged(method, params)
      (0...MAX_PAGES).each_with_object([]) do |page, entries|
        answer = get(method, **params, page: page)
        break entries unless answer.is_a?(Hash)

        entries.concat(Array(yield(answer)))
        break entries if page + 1 >= answer["TotalPages"].to_i
      end
    end

    def get(method, **params)
      sleep(@pause) if @calls.positive? && @pause.positive?
      @calls += 1
      @client.get(method, **params)
    end
  end
end
