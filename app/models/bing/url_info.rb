# encoding: UTF-8

require "csv"

module Bing
  # Bing's API gives no indexing verdict, so what it got back and when is
  # what a page is judged by.
  class UrlInfo
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_url_infos"

    belongs_to :crawled_page

    field :url, type: String
    field :fetched_at, type: Time
    # Nil where Bing answered 0, which it does for a page it hasn't fetched.
    field :http_status, type: Integer
    field :last_crawled_at, type: Time
    field :discovered_at, type: Time
    field :document_size, type: Integer
    field :anchor_count, type: Integer
    field :child_url_count, type: Integer
    field :is_page, type: Boolean
    # Kept with the last figures, so a page Bing refused still shows what it
    # knew before.
    field :error, type: String

    index({crawled_page_id: 1}, {unique: true})
    index({fetched_at: 1})

    # A constant each, so the tabs and the summary agree on what each holds.
    STATES = {
      "crawled" => ["Crawled", {:http_status.gte => 200, :http_status.lt => 300}],
      "redirected" => ["Redirected", {:http_status.gte => 300, :http_status.lt => 400}],
      "failed" => ["Error", {:http_status.gte => 400}],
      "not_crawled" => ["Not crawled", {http_status: nil, error: nil}],
      "refused" => ["Couldn't fetch", {:error.ne => nil}]
    }.freeze

    def state
      if error.present? then "refused"
      elsif http_status.nil? then "not_crawled"
      elsif http_status >= 400 then "failed"
      elsif http_status >= 300 then "redirected"
      else "crawled"
      end
    end

    def to_s
      url
    end

    class << self
      def to_csv(infos)
        CSV.generate do |csv|
          csv << ["URL", "State", "HTTP status", "Last crawled", "Discovered", "Size (bytes)", "Anchors", "Child URLs", "Fetched", "Error"]
          infos.each do |info|
            csv << [info.url, STATES.fetch(info.state).first, info.http_status, info.last_crawled_at&.utc&.iso8601, info.discovered_at&.utc&.iso8601,
              info.document_size, info.anchor_count, info.child_url_count, info.fetched_at&.utc&.iso8601, info.error]
          end
        end
      end
    end
  end
end
