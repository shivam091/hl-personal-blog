# encoding: UTF-8

require "csv"

module Yandex
  # One page Yandex was asked to crawl again, and what came of it, so what
  # the day's quota was spent on stays in view. Yandex's own list has only
  # those it took, so one it refused is known from here alone.
  class RecrawlRequest
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_recrawl_requests"

    REFUSED = "REFUSED"
    STATES = {
      "IN_PROGRESS" => "Waiting for Yandex",
      "DONE" => "Crawled",
      "FAILED" => "Couldn't be crawled",
      REFUSED => "Refused"
    }.freeze
    # Neither got Yandex to look at the page, so it's still due.
    UNMET = ["FAILED", REFUSED].freeze

    field :task_id, type: String
    field :url, type: String
    field :state, type: String
    field :requested_at, type: Time
    field :error, type: String

    # Sparse, as Yandex gives a request it refused no task.
    index({task_id: 1}, {unique: true, sparse: true})
    index({requested_at: -1, _id: 1})
    index({url: 1, requested_at: -1})

    validates :url, :state, presence: true

    # A state Yandex adds later is shown as it came.
    def state_label
      STATES.fetch(state, state)
    end

    class << self
      # Changed since Yandex last crawled them or was last asked to, or never
      # crawled at all; newest change first, as that's what a small quota is
      # best spent on.
      def waiting_urls
        crawled = UrlStatus.pluck(:url, :last_crawled_at).to_h
        asked = where(:state.nin => UNMET).pluck(:url, :requested_at).group_by(&:first).transform_values do |rows|
          rows.filter_map(&:last).max
        end
        SitemapPage.in_sitemap.pluck(:url, :last_modified_at)
          .select do |url, modified|
            (seen = [crawled[url], asked[url]].compact.max).nil? ||
              (modified && modified > seen)
          end
          .sort_by { |url, modified| [-(modified || Time.at(0)).to_f, url] }
          .map(&:first)
      end

      def to_csv(requests)
        CSV.generate do |csv|
          csv << ["URL", "State", "Requested", "Error"]
          requests.each do |request|
            csv << [request.url, request.state_label, request.requested_at&.utc&.iso8601, request.error]
          end
        end
      end
    end
  end
end
