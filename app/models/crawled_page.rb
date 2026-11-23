# encoding: UTF-8

class CrawledPage
  include Mongoid::Document
  include StripAttribute

  field :url, type: String
  field :last_modified_at, type: Time
  field :indexed, type: Boolean, default: false
  # So a request is followed until an inspection finds the page indexed.
  field :index_requested_at, type: Time
  # When IndexNow last accepted the page, so one changed after that, or
  # refused since, is sent again.
  field :index_now_submitted_at, type: Time
  field :index_now_attempted_at, type: Time
  field :index_now_status, type: Integer
  # Kept until a later submission is accepted, so a refusal stays in view.
  field :index_now_error, type: String
  # Kept rather than deleting the page, so IndexNow can be told it went;
  # cleared if it comes back.
  field :removed_from_sitemap_at, type: Time

  has_one :url_inspection, class_name: "Google::SearchConsole::UrlInspection", dependent: :destroy
  has_one :bing_url_info, class_name: "Bing::UrlInfo", dependent: :destroy

  index({url: 1}, {unique: true})
  # So unindexed pages can be listed newest first, and queued for inspection
  # oldest request first, without a scan.
  index({indexed: 1, last_modified_at: -1})
  index({indexed: 1, index_requested_at: 1})

  MAX_URL_LENGTH = 2048

  strip_attributes! :url

  validates :url, presence: true, uniqueness: true, length: {maximum: MAX_URL_LENGTH}
  validate :url_must_be_http
  validate :last_modified_at_must_be_valid_past_time
  # Mongoid turns unreadable input ("maybe") into nil, which must not pass
  # silently as "not indexed".
  validates :indexed, inclusion: {in: [true, false], message: "must be yes or no"}

  scope :indexed, -> { where(indexed: true) }
  scope :not_indexed, -> { where(indexed: false) }
  scope :index_requested, -> { not_indexed.where(:index_requested_at.ne => nil) }

  # A constant so the Waiting tab and a submission agree on what's waiting.
  INDEX_NOW_WAITING = {"$or" => [
    {index_now_submitted_at: nil},
    {"$expr" => {"$gt" => %w[$last_modified_at $index_now_submitted_at]}},
    {"$expr" => {"$gt" => %w[$removed_from_sitemap_at $index_now_submitted_at]}}
  ]}.freeze

  scope :index_now_waiting, -> { where(INDEX_NOW_WAITING) }
  scope :in_sitemap, -> { where(removed_from_sitemap_at: nil) }
  scope :removed_from_sitemap, -> { where(:removed_from_sitemap_at.ne => nil) }

  class << self
    # A day is IST's, as dates are everywhere here.
    def for_index_now(ids: nil, since: nil, every: false)
      return where(:_id.in => ids) if ids.present?
      # Removed pages go once, as waiting ones, not with every send after.
      return in_sitemap if every
      return index_now_waiting unless since

      day = since.to_date.in_time_zone.beginning_of_day
      any_of({:last_modified_at.gte => day}, {:removed_from_sitemap_at.gte => day})
    end
  end

  def to_s
    url
  end

  def index_now_state
    if index_now_error.present? then :refused
    elsif removed_from_sitemap_at
      index_now_submitted_at && index_now_submitted_at >= removed_from_sitemap_at ? :removal_sent : :removed
    elsif index_now_submitted_at.nil? then :not_sent
    elsif last_modified_at && last_modified_at > index_now_submitted_at then :changed
    else :accepted
    end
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
