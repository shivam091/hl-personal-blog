# encoding: UTF-8

module Seznam
  # Only samples, since Seznam names at most 1,000 addresses of each kind, so
  # one missing here isn't proof of anything.
  class SampleUrl
    include Mongoid::Document

    store_in client: :other_services, collection: "seznam_sample_urls"

    KINDS = {
      "error" => "Error",
      "redirect" => "Redirect",
      "index" => "In the index"
    }.freeze

    field :kind, type: String
    field :url, type: String
    # Seznam gives no dates with its lists, so nothing else tells new from old.
    field :first_seen_on, type: Date

    index({kind: 1, url: 1}, {unique: true})

    validates :kind, inclusion: {in: KINDS.keys}
    validates :url, presence: true

    scope :newest, -> { order(first_seen_on: :desc, url: :asc) }

    class << self
      # A trailing slash alone doesn't make it another page.
      def indexed_outside_sitemap
        known = SitemapPage.in_sitemap.pluck(:url).to_set do |url|
          url.chomp("/")
        end
        where(kind: "index").newest.reject do |sample|
          known.include?(sample.url.chomp("/"))
        end
      end
    end
  end
end
