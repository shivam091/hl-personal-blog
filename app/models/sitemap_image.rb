# encoding: UTF-8

require "csv"

# Kept apart from sitemap pages so page counts, coverage and speed reports
# stay about pages only.
class SitemapImage
  include Mongoid::Document
  include StripAttribute

  field :url, type: String
  # Needed since Google indexes an image through the page that shows it.
  field :page_url, type: String
  # The page's lastmod, as image entries carry no date of their own.
  field :last_modified_at, type: Time

  index({url: 1}, {unique: true})

  strip_attributes! :url, :page_url

  validates :url, presence: true, uniqueness: true, length: {maximum: SitemapPage::MAX_URL_LENGTH}

  CSV_HEADERS = ["Image URL", "Page URL", "Last modified"].freeze

  class << self
    def counts_by_page(page_urls)
      where(:page_url.in => page_urls).pluck(:page_url).tally
    end

    def to_csv(images)
      CSV.generate do |csv|
        csv << CSV_HEADERS
        images.each do |image|
          csv << [image.url, image.page_url, image.last_modified_at&.utc&.iso8601]
        end
      end
    end
  end

  def to_s
    url
  end
end
