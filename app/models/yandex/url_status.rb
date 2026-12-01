# encoding: UTF-8

require "csv"

module Yandex
  # Yandex can't be asked about one URL, so each page's status is read off
  # its lists of pages in search, pages that came or went, and pages crawled.
  class UrlStatus
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_url_statuses"

    STATES = {
      "in_search" => "In search",
      "excluded" => "Excluded",
      "crawled" => "Crawled, not in search",
      "unknown" => "Not found by Yandex"
    }.freeze

    # In the words of Yandex's help pages, so a reason can be looked up there.
    REASONS = {
      "LOW_QUALITY" => "Low quality",
      "DUPLICATE" => "Duplicate of another page",
      "NOT_CANONICAL" => "Another page is canonical",
      "NOT_MAIN_MIRROR" => "On a secondary mirror of the site",
      "REDIRECT_NOTSEARCHABLE" => "Redirects to another page",
      "NO_INDEX" => "noindex",
      "ROBOTS_URL_ERROR" => "Blocked by robots.txt",
      "ROBOTS_HOST_ERROR" => "Whole site blocked by robots.txt",
      "CLEAN_PARAMS" => "Clean-param directive",
      "HTTP_ERROR" => "HTTP error",
      "HOST_ERROR" => "Couldn't connect to the site",
      "PARSER_ERROR" => "Couldn't read the page",
      "NOTHING_FOUND" => "Unknown to Yandex, or long unavailable",
      "OTHER" => "No up-to-date data"
    }.freeze

    belongs_to :sitemap_page

    field :url, type: String
    field :state, type: String
    field :title, type: String
    field :http_status, type: Integer
    field :last_crawled_at, type: Time
    field :event_at, type: Time
    # Yandex's own code, so one it adds later isn't lost.
    field :excluded_reason, type: String
    # So a page excluded over a redirect or canonical shows which to fix.
    field :target_url, type: String
    field :fetched_at, type: Time

    index({sitemap_page_id: 1}, {unique: true})
    index({state: 1})

    validates :state, inclusion: {in: STATES.keys}

    def to_s
      url
    end

    # A code Yandex adds later is shown as it came.
    def reason
      REASONS.fetch(excluded_reason, excluded_reason)
    end

    class << self
      # Most common first, since one cause often explains most of them.
      def exclusions(statuses)
        statuses.where(state: "excluded").pluck(:excluded_reason).tally.sort_by do |code, count|
          [-count, code.to_s]
        end
      end

      def to_csv(statuses)
        CSV.generate do |csv|
          csv << ["URL", "State", "Reason", "HTTP status", "Title", "Last crawled", "Came or went", "Leads to", "Checked"]
          statuses.each do |status|
            csv << [status.url, STATES.fetch(status.state), status.reason, status.http_status, status.title, status.last_crawled_at&.utc&.iso8601,
              status.event_at&.utc&.iso8601, status.target_url, status.fetched_at&.utc&.iso8601]
          end
        end
      end
    end
  end
end
