# encoding: UTF-8

require "csv"

class SitemapPage
  include Mongoid::Document
  include StripAttribute

  field :url, type: String
  field :last_modified_at, type: Time
  # Kept rather than deleting the page, so search engines can be told it
  # went.
  field :removed_from_sitemap_at, type: Time

  has_one :url_inspection, class_name: "Google::SearchConsole::UrlInspection", dependent: :destroy
  has_one :index_request, class_name: "Google::SearchConsole::IndexRequest", dependent: :destroy
  has_one :bing_url_info, class_name: "Bing::UrlInfo", dependent: :destroy
  has_one :index_now_page, class_name: "Bing::IndexNowPage", dependent: :destroy
  has_one :yandex_url_status, class_name: "Yandex::UrlStatus", dependent: :destroy
  has_one :brave_page_status, class_name: "Brave::PageStatus", dependent: :destroy

  index({url: 1}, {unique: true})

  MAX_URL_LENGTH = 2048

  strip_attributes! :url

  validates :url, presence: true, uniqueness: true, length: {maximum: MAX_URL_LENGTH}
  validate :url_must_be_http
  validate :last_modified_at_must_be_valid_past_time

  scope :in_sitemap, -> { where(removed_from_sitemap_at: nil) }
  scope :removed_from_sitemap, -> { where(:removed_from_sitemap_at.ne => nil) }

  CSV_HEADERS = ["URL", "Images", "Last modified", "Removed from sitemap"].freeze

  class << self
    def to_csv(pages)
      pages = pages.to_a
      images = SitemapImage.counts_by_page(pages.map(&:url))
      CSV.generate do |csv|
        csv << CSV_HEADERS
        pages.each do |page|
          csv << [page.url, images.fetch(page.url, 0), page.last_modified_at&.utc&.iso8601, page.removed_from_sitemap_at&.utc&.iso8601]
        end
      end
    end
  end

  def to_s
    url
  end

  # A concurrent save of the same URL can slip past the uniqueness
  # validation; it should surface as a form error, not a crash.
  def save(...)
    super
  rescue Mongo::Error::OperationFailure => e
    raise unless e.code == 11000 # duplicate key

    errors.add(:url, :taken)
    false
  end

  private

  def url_must_be_http
    return if url.blank?

    uri = URI.parse(url)
    errors.add(:url, "must be an http(s) URL") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError # includes URLs containing whitespace
    errors.add(:url, "must be an http(s) URL")
  end

  # Required, but not via presence: Mongoid turns unparseable input into nil
  # too, and only the raw value tells "left blank" from "mistyped", so just
  # one message shows. A future date can only be a mistake.
  def last_modified_at_must_be_valid_past_time
    if last_modified_at.nil?
      errors.add(:last_modified_at, last_modified_at_before_type_cast.present? ? "is not a valid date and time" : :blank)
    elsif last_modified_at > 1.minute.from_now # allow for clock skew
      errors.add(:last_modified_at, "can't be in the future")
    end
  end
end
