# encoding: UTF-8

require "csv"

module Seznam
  class UrlStatus
    include Mongoid::Document

    store_in client: :other_services, collection: "seznam_url_statuses"

    STATES = {
      "indexed" => "In the index",
      "crawled" => "Crawled, not in the index",
      "redirect" => "Redirects",
      "error" => "Error",
      "unknown" => "Not found by Seznam"
    }.freeze

    belongs_to :sitemap_page

    field :url, type: String
    field :state, type: String
    field :title, type: String
    field :description, type: String
    field :last_crawled_at, type: Time
    # When Seznam's indexer last processed the page, which it does whether
    # or not it then keeps the page in the index.
    field :indexed_at, type: Time
    # Seznam gives no date a page entered its index, so this is taken from
    # the first sync that found it there, and kept should it drop out.
    field :first_indexed_at, type: Time
    field :fetched_at, type: Time

    index({sitemap_page_id: 1}, {unique: true})
    index({state: 1})

    validates :state, inclusion: {in: STATES.keys}

    def to_s
      url
    end

    class << self
      def to_csv(statuses)
        CSV.generate do |csv|
          csv << ["URL", "State", "Title", "Description", "Last crawled", "Index processed", "First seen indexed", "Checked"]
          statuses.each do |status|
            csv << [status.url, STATES.fetch(status.state), status.title, status.description, status.last_crawled_at&.utc&.iso8601,
              status.indexed_at&.utc&.iso8601, status.first_indexed_at&.utc&.iso8601, status.fetched_at&.utc&.iso8601]
          end
        end
      end
    end
  end
end
