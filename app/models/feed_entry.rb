# encoding: UTF-8

require "csv"

# A copy of the blog's Atom feed, so what's been published can be searched
# by type, tag, and category without reading the XML. The feed is the source
# of truth, so entries change only by syncing, never by hand.
class FeedEntry
  include Mongoid::Document
  include StripAttribute

  TYPES = %w[post tutorial snippet series project goodie].freeze
  CSV_HEADERS = ["#", "URL", "Title", "Description", "Type", "Published", "Updated", "Tags", "Categories"].freeze
  # Commas rather than another character; no tag or category on the blog
  # contains one.
  NAME_SEPARATOR = ","
  MAX_URL_LENGTH = 2048
  NOTIFY_DAYS = 3
  # Well past what one mail can take to time out, so a slow send isn't
  # mistaken for one a restart cut short.
  NOTIFY_STALLED_AFTER = 15.minutes
  NOT_SENT = "Not sent yet"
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
  # Kept, so no one is told about the same entry twice.
  field :notified_at, type: Time
  field :notified_count, type: Integer
  # So a bounced address or a broken mail setup can be seen without the logs,
  # which Render keeps only briefly.
  field :notification_failures, type: Array, default: -> { [] }
  # Kept apart from the time it was sent, which has to stay put while this
  # is renewed with every mail.
  field :notification_active_at, type: Time
  field :notification_claim, type: String

  # One-sided, so syncing an entry never has to rewrite every tag it uses.
  has_and_belongs_to_many :tags, inverse_of: nil, index: true
  has_and_belongs_to_many :categories, inverse_of: nil, index: true

  index({type: 1})
  # Sorts carry an _id tiebreaker, which an index without it can't serve.
  index({published_at: -1, _id: 1})
  index({last_modified_at: -1})

  strip_attributes! :_id, :name, :type, :thumbnail_url

  scope :idle, -> {
    any_of({notification_active_at: nil}, {:notification_active_at.lte => NOTIFY_STALLED_AFTER.ago})
  }

  validates :url, presence: true, length: {maximum: MAX_URL_LENGTH}, http_url: true
  validates :thumbnail_url, length: {maximum: MAX_URL_LENGTH}
  validates :name, :published_at, :last_modified_at, presence: true
  validates :type, inclusion: {
    in: TYPES,
    message: "must be one of #{TYPES.join(", ")}"
  }

  # Apart from the feed's XML, so saving an entry doesn't depend on parsing
  # it. `label` is kept so an error points at the entry to fix.
  Source = Struct.new(
    :label,
    :url,
    :name,
    :description,
    :type,
    :thumbnail_url,
    :published_at,
    :last_modified_at,
    :tags,
    :categories,
    keyword_init: true
  )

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
          category_ids: source.categories.filter_map do |name|
            category_ids[name.to_s.strip]
          end.uniq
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

    # By day, so a rise can be put down to a post.
    def published_names(period)
      period.apply_times(self, :published_at).order(published_at: :asc)
        .only(:_id, :name, :published_at).group_by do |entry|
          entry.published_at.to_date
        end.transform_values { |entries| entries.map(&:name) }
    end

    # Only sends that finished, since a count still going out isn't one yet.
    def recently_notified(scope, limit: 12)
      scope.idle.where(:notified_at.ne => nil, :notified_count.ne => nil).order(notified_at: :desc).limit(limit)
        .only(:_id, :name, :notified_at, :notified_count, :notification_failures).to_a.reverse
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

  # Only in the first few days after it was published, counted in the blog's
  # time zone, so subscribers hear about a post while it's news, and an old
  # one is never announced as new.
  def notifiable?
    notified_at.nil? &&
      published_at.present? &&
      published_at.in_time_zone.to_date > NOTIFY_DAYS.days.ago.to_date
  end

  # A send cut short by a restart can't say that it stopped, so one that has
  # gone quiet counts as over.
  def notifying?
    notification_active_at.present? &&
      notification_active_at > NOTIFY_STALLED_AFTER.ago
  end

  # Two clicks mustn't both mail everyone. A restart can cut the send short
  # at any point, so everyone counts as undelivered until their mail is out.
  def claim_notification!
    return unless notifiable?

    waiting = NewsletterSubscriber.order(subscribed_at: :asc).pluck(:email).map do |email|
      {"email" => email, "error" => NOT_SENT}
    end
    claim_sending(self.class.where(_id: url, notified_at: nil), notified_at: Time.current, notification_failures: waiting)
  end

  # An entry that can still be sent to everyone would reach these addresses
  # anyway. Unlike the first send, any day will do, since the others have
  # already heard about it.
  def resendable?
    notification_failures.present? && !notifiable? && !notifying?
  end

  # Two clicks mustn't mail the same people twice.
  def claim_resend!
    return unless resendable?

    claim_sending(self.class.idle.where(:_id => url, "notification_failures.0" => {"$exists" => true}))
  end

  # No one who has left since may be mailed.
  # When none got through, the fault is likely the mail setup, so the entry
  # is left to be sent again once that's fixed.
  def notify_subscribers(claim)
    emails = notification_failures.map { |failure| failure["email"] }
    sent = NewsletterSubscriber.where(:email.in => emails).order(subscribed_at: :asc).count do |subscriber|
      notify(subscriber, claim)
    end
    finish_sending(claim)
    sent
  end

  private

  def claim_sending(entries, changes = {})
    claim = SecureRandom.hex(8)
    claimed = entries.find_one_and_update({
      "$set" => {
        notified_count: notified_count.to_i,
        notification_claim: claim,
        notification_active_at: Time.current,
        **changes
      }
    })
    return unless claimed

    reload
    claim
  end

  # A send that was only slow would mail people twice if it carried on after
  # another has taken over.
  def notify(subscriber, claim)
    waiting = self.class.where(:_id => url, :notification_claim => claim, "notification_failures.email" => subscriber.email)
    unless waiting.find_one_and_update({"$set" => {notification_active_at: Time.current}})
      return false
    end

    error = delivery_error(subscriber)
    if error
      failure = {
        "email" => subscriber.email,
        "error" => error,
        "failed_at" => Time.current
      }
      waiting.find_one_and_update({"$set" => {"notification_failures.$" => failure}})
    else
      waiting.find_one_and_update({
        "$pull" => {notification_failures: {email: subscriber.email}},
        "$inc" => {notified_count: 1}
      })
    end
    error.nil?
  end

  # One bad address mustn't keep the rest from hearing about the entry.
  def delivery_error(subscriber)
    NewsletterMailer.new_entry(self, subscriber).message
    nil
  rescue => e
    Rails.logger.warn("New entry mail to #{subscriber.email}: #{e.message}")
    "#{e.class}: #{e.message}"
  end

  def finish_sending(claim)
    reload
    subscribed = NewsletterSubscriber.where(:email.in => notification_failures.map do |failure|
      failure["email"]
    end).pluck(:email)
    # Whoever has left since would otherwise be offered for a resend forever.
    changes = {"$pull" => {notification_failures: {email: {"$nin" => subscribed}}}}
    over = {notification_claim: "", notification_active_at: ""}
    if notified_count.to_i.zero? && NewsletterSubscriber.exists?
      changes["$unset"] = {**over, notified_at: "", notified_count: ""}
    else
      changes["$unset"] = over
      changes["$set"] = {notified_at: notified_at || Time.current}
    end
    self.class.where(_id: url, notification_claim: claim).find_one_and_update(changes)
    reload
  end

  def names_in_order(records, ids)
    records.index_by(&:id).values_at(*ids).compact.map(&:name)
  end
end
