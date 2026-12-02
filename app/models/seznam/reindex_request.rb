# encoding: UTF-8

require "csv"

module Seznam
  # Seznam keeps no list of these, so what the day's limit was spent on is
  # known from here alone.
  class ReindexRequest
    include Mongoid::Document

    store_in client: :other_services, collection: "seznam_reindex_requests"

    SENT = "sent"
    CRAWLED = "crawled"
    REFUSED = "refused"
    STATES = {
      SENT => "Waiting for Seznam",
      CRAWLED => "Crawled since",
      REFUSED => "Refused"
    }.freeze

    field :url, type: String
    field :state, type: String
    field :requested_at, type: Time
    field :error, type: String

    index({requested_at: -1, _id: 1})
    index({url: 1, requested_at: -1})

    validates :url, presence: true
    validates :state, inclusion: {in: STATES.keys}

    def state_label
      STATES.fetch(state)
    end

    class << self
      # Asking again for a page Seznam has already seen as it stands would
      # waste the day's limit, and the newest changes matter most to readers.
      def waiting_urls
        crawled = UrlStatus.pluck(:url, :last_crawled_at).to_h
        asked = where(:state.ne => REFUSED).pluck(:url, :requested_at).group_by(&:first).transform_values do |rows|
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

      # Seznam never says what came of a request; a crawl after it is the
      # only sign.
      def settle
        crawled = UrlStatus.pluck(:url, :last_crawled_at).to_h
        where(state: SENT).each do |request|
          request.set(state: CRAWLED) if crawled[request.url]&.>(request.requested_at)
        end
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
