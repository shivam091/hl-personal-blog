# encoding: UTF-8

module Bing
  # Bing keeps no history of crawl issues and takes days to drop a fixed
  # one, so a copy is kept per day to see when an issue came and went.
  class CrawlIssue
    include Mongoid::Document
    include DailySnapshot

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_crawl_issues"

    # Bing packs all of a page's issues into one number, which says nothing
    # on a page until it's split by bit.
    ISSUES = {
      1 => "301 (moved permanently)",
      2 => "302 (moved temporarily)",
      4 => "4xx (client error)",
      8 => "5xx (server error)",
      16 => "Blocked by robots.txt",
      32 => "Contains malware",
      64 => "Important page blocked by robots.txt",
      128 => "DNS error",
      256 => "Timeout"
    }.freeze

    field :url, type: String
    field :http_code, type: Integer
    # Bing's bit flags as sent, so a flag it adds later isn't lost.
    field :issues, type: Integer, default: 0
    field :in_links, type: Integer, default: 0

    key_fields :url

    index({date: 1, url: 1}, {unique: true})

    validates :url, presence: true

    def issue_labels
      labels = ISSUES.filter_map do |bit, label|
        label if issues.to_i.anybits?(bit)
      end
      unknown = issues.to_i & ~ISSUES.keys.sum
      unknown.positive? ? [*labels, "Other (#{unknown})"] : labels
    end
  end
end
