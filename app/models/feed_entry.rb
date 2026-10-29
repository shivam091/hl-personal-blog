# encoding: UTF-8

require "csv"

# A copy of the blog's Atom feed, so what's been published can be searched
# by type, tag, and category without reading the XML. The feed is the source
# of truth, so entries change only by syncing, never by hand.
class FeedEntry
  include Mongoid::Document
  include StripAttribute

  TYPES = %w[post tutorial snippet series].freeze
  CSV_HEADERS = ["#", "URL", "Title", "Description", "Type", "Published", "Updated", "Tags", "Categories"].freeze
  # Commas rather than another character; no tag or category on the blog
  # contains one.
  NAME_SEPARATOR = ","
  MAX_URL_LENGTH = 2048
  # Keyed on the entry's Atom id, which is its URL, so a sync can never
  # store the same entry twice.
  field :_id, type: String, overwrite: true, default: nil
  alias_attribute :url, :_id
  field :name, type: String
  field :description, type: String
  field :type, type: String
  field :thumbnail_url, type: String
  field :published_at, type: Time
  field :last_modified_at, type: Time

  # One-sided, so syncing an entry never has to rewrite every tag it uses.
  has_and_belongs_to_many :tags, inverse_of: nil, index: true
  has_and_belongs_to_many :categories, inverse_of: nil, index: true

  index({type: 1})
  # Sorts carry an _id tiebreaker, which an index without it can't serve.
  index({published_at: -1, _id: 1})
  index({last_modified_at: -1})

  strip_attributes! :_id, :name, :type, :thumbnail_url

  validates :url, presence: true, length: {maximum: MAX_URL_LENGTH}
  validate :url_must_be_http
  validates :thumbnail_url, length: {maximum: MAX_URL_LENGTH}
  validates :name, :published_at, :last_modified_at, presence: true
  validates :type, inclusion: {in: TYPES, message: "must be one of #{TYPES.join(", ")}"}

  # Apart from the feed's XML, so saving an entry doesn't depend on parsing
  # it. `label` is kept so an error points at the entry to fix.
  Source = Struct.new(:label, :url, :name, :description, :type, :thumbnail_url, :published_at, :last_modified_at, :tags, :categories, keyword_init: true)

  def to_s
    url
  end

  # In the feed's order rather than the database's, so they read as the
  # feed lists them.
  def tag_names
    names_in_order(tags, tag_ids)
  end

  def category_names
    names_in_order(categories, category_ids)
  end

  class << self
    # Bad entries are reported rather than aborting, so one broken entry
    # doesn't keep the rest of the feed out.
    def import(sources, result = SyncResult.empty)
      # One query each up front instead of one per entry.
      tag_ids = Tag.ids_by_name(sources.flat_map(&:tags), result.errors)
      category_ids = Category.ids_by_name(sources.flat_map(&:categories), result.errors)
      entries = where(:_id.in => sources.map(&:url)).index_by(&:url)

      sources.each do |source|
        entry = entries[source.url] || new(url: source.url)
        entry.assign_attributes(
          name: source.name,
          description: source.description,
          type: source.type,
          thumbnail_url: source.thumbnail_url,
          published_at: source.published_at,
          last_modified_at: source.last_modified_at,
          tag_ids: source.tags.filter_map { |name| tag_ids[name.to_s.strip] }.uniq,
          category_ids: source.categories.filter_map { |name| category_ids[name.to_s.strip] }.uniq
        )
        save_entry(entry, source.label, result)
        # A source listing the same URL twice updates it the second time
        # rather than failing as a duplicate.
        entries[entry.url] = entry if entry.persisted?
      end

      result
    end

    def to_csv(entries = order(published_at: :desc))
      CSV.generate do |csv|
        csv << CSV_HEADERS
        entries.includes(:tags, :categories).each.with_index(1) do |entry, number|
          csv << [
            number,
            entry.url,
            entry.name,
            entry.description,
            entry.type,
            entry.published_at&.utc&.iso8601(3),
            entry.last_modified_at&.utc&.iso8601(3),
            entry.tag_names.join("#{NAME_SEPARATOR} "),
            entry.category_names.join("#{NAME_SEPARATOR} ")
          ]
        end
      end
    end

    private

    def save_entry(entry, label, result)
      return result.unchanged += 1 unless entry.new_record? || entry.changed?

      outcome = entry.new_record? ? :created : :updated
      if entry.save
        result[outcome] += 1
      else
        result.errors << "#{label}: #{entry.errors.full_messages.to_sentence}"
      end
    end
  end

  private

  def names_in_order(records, ids)
    records.index_by(&:id).values_at(*ids).compact.map(&:name)
  end

  def url_must_be_http
    return if url.blank?

    uri = URI.parse(url)
    errors.add(:url, "must be an http(s) URL") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError # includes URLs containing whitespace
    errors.add(:url, "must be an http(s) URL")
  end
end
