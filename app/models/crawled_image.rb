# encoding: UTF-8

# An image the blog's sitemap lists (<image:loc>), kept apart from crawled
# pages so page counts, coverage and speed reports stay about pages only.
class CrawledImage
  include Mongoid::Document
  include StripAttribute

  field :url, type: String
  # The page the sitemap lists it under, since Google indexes an image
  # through the page that shows it.
  field :page_url, type: String
  # The page's lastmod, as image entries carry no date of their own.
  field :last_modified_at, type: Time

  has_one :image_inspection, class_name: "Google::SearchConsole::ImageInspection", dependent: :destroy

  index({url: 1}, {unique: true})

  strip_attributes! :url, :page_url

  validates :url, presence: true, uniqueness: true, length: {maximum: CrawledPage::MAX_URL_LENGTH}

  def to_s
    url
  end
end
