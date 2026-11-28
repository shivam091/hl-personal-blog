# encoding: UTF-8

module Bing
  # Bing's crawl figures as it has them now, day by day: only how things
  # stand is wanted here, so days Bing has let go of are let go of too.
  class CrawlStat
    include Mongoid::Document
    include DailyStat

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_crawl_stats"

    field :crawled_pages, type: Integer, default: 0
    field :crawl_errors, type: Integer, default: 0
    # The rest count pages as they stood that day, not that day's crawling
    # (a day of 56 requests can show one 2xx), so they're read off the
    # latest day rather than added up.
    field :in_index, type: Integer, default: 0
    field :in_links, type: Integer, default: 0
    field :code_2xx, type: Integer, default: 0
    field :code_301, type: Integer, default: 0
    field :code_302, type: Integer, default: 0
    field :code_4xx, type: Integer, default: 0
    field :code_5xx, type: Integer, default: 0
    field :other_codes, type: Integer, default: 0
    field :blocked_by_robots_txt, type: Integer, default: 0
    field :dns_failures, type: Integer, default: 0
    field :connection_timeouts, type: Integer, default: 0
    field :contains_malware, type: Integer, default: 0

    key_fields

    index({date: 1}, {unique: true})

    RESPONSES = {
      code_2xx: "2xx (OK)", code_301: "301 (moved permanently)", code_302: "302 (moved temporarily)",
      code_4xx: "4xx (client error)", code_5xx: "5xx (server error)", other_codes: "Other codes"
    }.freeze
    FAILURES = {
      blocked_by_robots_txt: "Blocked by robots.txt", dns_failures: "DNS failures",
      connection_timeouts: "Connection timeouts", contains_malware: "Contains malware"
    }.freeze

    # So the export's headings match the page's rather than Rails' guesses
    # ("Dns failures", "In index").
    CSV_LABELS = {
      crawled_pages: "Crawl requests", crawl_errors: "Crawl errors", in_index: "Indexed pages", in_links: "Inbound links",
      **RESPONSES, **FAILURES
    }.transform_keys(&:to_s).freeze

    # Bing doesn't say "Other codes" are errors, so counting them could raise
    # a false alarm.
    def problems
      {crawl_errors: CSV_LABELS["crawl_errors"], **RESPONSES.slice(:code_4xx, :code_5xx), **FAILURES}
        .filter_map { |field, label| [label, self[field]] if self[field].to_i.positive? }
    end

    class << self
      def human_attribute_name(attribute, options = {})
        CSV_LABELS.fetch(attribute.to_s) { super }
      end

      # A day missing from Bing's answer is one it no longer keeps, so it
      # goes, leaving only what Bing would show now.
      def replace(rows, result = SyncResult.empty)
        sync(rows, result)
        where(:date.nin => rows.map { |row| row[:date] }).delete_all
        result
      end
    end
  end
end
