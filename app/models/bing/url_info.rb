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
    # Nil where Bing answered 0, which it does for a page it hasn't fetched
    # and for many it has, so the crawl date says which.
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

    # On the model rather than in the sync, so every saved answer, refusals
    # included, is kept for the day whoever saves it.
    after_save { UrlInfoSnapshot.record(self) }

    # A constant each, so the tabs and the summary agree on what each holds.
    # A page with a crawl date was crawled whatever code came with it, as
    # Bing answers 0 for pages it has crawled too; what Bing knew stays when
    # a later check is refused, so "couldn't fetch" is only a page with
    # nothing known.
    UNKNOWN_CODE = {"http_status" => nil}.freeze
    STATES = {
      "crawled" => ["Crawled", {"$or" => [{"http_status" => {"$gte" => 200, "$lt" => 300}}, {**UNKNOWN_CODE, "last_crawled_at" => {"$ne" => nil}}]}],
      "redirected" => ["Redirected", {"http_status" => {"$gte" => 300, "$lt" => 400}}],
      "failed" => ["Error", {"http_status" => {"$gte" => 400}}],
      "not_crawled" => ["Not crawled", {**UNKNOWN_CODE, "last_crawled_at" => nil, "error" => nil}],
      "refused" => ["Couldn't fetch", {**UNKNOWN_CODE, "last_crawled_at" => nil, "error" => {"$ne" => nil}}]
    }.freeze

    def state
      code = http_status.to_i
      if code >= 400 then "failed"
      elsif code >= 300 then "redirected"
      elsif code >= 200 || last_crawled_at then "crawled"
      elsif error.present? then "refused"
      else "not_crawled"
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
