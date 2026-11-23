# encoding: UTF-8

require "csv"

module Bing
  # One URL sent through Bing's URL Submission API, and Bing's answer, so
  # what was spent from the day's small quota, and on what, stays in view.
  class UrlSubmission
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_url_submissions"

    field :url, type: String
    field :submitted_at, type: Time
    # Kept with the URL, so one Bing refused is still waiting to be sent.
    field :error, type: String

    index({submitted_at: -1, _id: 1})
    index({url: 1, submitted_at: -1})

    validates :url, :submitted_at, presence: true

    STATUS_TABS = {"accepted" => ["Accepted", {error: nil}], "refused" => ["Refused", {:error.ne => nil}]}.freeze

    scope :accepted, -> { where(error: nil) }

    def accepted?
      error.nil?
    end

    class << self
      # Pages in the sitemap changed since Bing last accepted them, or never
      # sent, newest change first, as IndexNow counts its waiting ones.
      def waiting_urls
        sent = accepted.pluck(:url, :submitted_at).each_with_object({}) do |(url, at), latest|
          latest[url] = at if latest[url].nil? || at > latest[url]
        end
        CrawledPage.in_sitemap.pluck(:url, :last_modified_at)
          .select { |url, modified| sent[url].nil? || (modified && modified > sent[url]) }
          .sort_by { |url, modified| [-(modified || Time.at(0)).to_f, url] }
          .map(&:first)
      end

      def to_csv(submissions)
        CSV.generate do |csv|
          csv << ["URL", "Submitted", "Status", "Error"]
          submissions.each do |submission|
            csv << [submission.url, submission.submitted_at&.utc&.iso8601, submission.accepted? ? "Accepted" : "Refused", submission.error]
          end
        end
      end
    end
  end
end
