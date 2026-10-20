# encoding: UTF-8

require "csv"

class NewsletterSubscriber
  include Mongoid::Document
  include FromCountry

  CSV_HEADERS = ["Email", "Country", "Subscribed"].freeze
  SOURCES = {"footer" => "Footer", "article_end" => "End of an article", "article_inline" => "Within an article"}.freeze

  field :email, type: String
  field :country, type: String
  # camelCase because these are the frontend's own keys in the shared live database.
  field :subscribedAt, type: Time, as: :subscribed_at
  # Sign-ups from before the blog recorded which form they came through
  # have neither.
  field :source, type: String
  field :sourcePage, type: String, as: :source_page

  validates :email, presence: true

  # People type their address in different cases on different forms.
  scope :with_email, ->(email) { where(email: /\A#{Regexp.escape(email.to_s)}\z/i) }

  def source_label
    self.class.source_label(source)
  end

  def messages
    Message.with_email(email).order(created_at: :desc)
  end

  class << self
    # A form the blog adds later still shows, by its id, before it's named here.
    def source_label(source)
      SOURCES.fetch(source.to_s) { source.presence || "Unknown" }
    end

    # Missing countries counted under the blog's unknown code, so they aren't lost.
    def country_counts(scope)
      scope.only(:country).each_with_object(Hash.new(0)) do |subscriber, counts|
        counts[subscriber.country_code] += 1
      end
    end

    def signup_days(scope)
      scope.only(:subscribedAt).filter_map { |subscriber| subscriber.subscribed_at&.to_date }.sort
    end

    # The list's size at each bucket's end, from the first sign-up on.
    def running_totals(days, by:, today: Date.current)
      return {} if days.empty?

      total = 0
      bucket = ChartGranularity::BUCKETS.fetch(by)
      counts = days.map(&bucket).tally
      (days.first..today).map(&bucket).uniq.index_with { |start| total += counts.fetch(start, 0) }
    end

    def to_csv(subscribers = order(subscribed_at: :desc))
      CSV.generate do |csv|
        csv << CSV_HEADERS
        subscribers.each do |subscriber|
          csv << [subscriber.email, subscriber.country, subscriber.subscribed_at&.utc&.iso8601(3)]
        end
      end
    end
  end
end
