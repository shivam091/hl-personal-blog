# encoding: UTF-8

class NewsletterStats
  # A week either side of publishing, long enough for a reader to find an
  # entry and short enough that the next one rarely overlaps.
  SIGNUP_WINDOW = 7
  EXPORTS = {
    "entries" => "Sign-ups around each entry",
    "sends" => "Emails sent"
  }.freeze

  EntrySignups = Struct.new(
    :entry,
    :before,
    :after,
    :complete,
    keyword_init: true
  ) do
    def change
      after - before
    end
  end
  Sends = Struct.new(:start, :sent, :undelivered, keyword_init: true)

  attr_reader :period, :country, :sends_by

  def initialize(period, country: nil, by: "day", today: Date.current)
    @period = period
    @country = country
    @sends_by = by.to_sym
    @today = today
  end

  def list_size
    subscribers.count
  end

  def new_subscribers(within = period)
    within.apply_times(subscribers(within.country || country), :subscribed_at).count
  end

  # Entries published in the period, newest first, each against the week
  # before it, so a jump in sign-ups can be put down to one entry.
  def signups_around_entries(within = period)
    entries = within.apply_times(FeedEntry, :published_at)
                .order(published_at: :desc)
                .only(:_id, :name, :published_at)
                .to_a
    return [] if entries.empty?

    first = entries.last.published_at.to_date - SIGNUP_WINDOW
    last = entries.first.published_at.to_date + SIGNUP_WINDOW - 1

    days = subscribers(within.country || country)
             .where(subscribed_at: span(first, last))
             .pluck(:subscribed_at)
             .map { |time| time.in_time_zone.to_date }

    entries.map do |entry|
      published = entry.published_at.in_time_zone.to_date
      EntrySignups.new(
        entry: entry,
        before: days.count do |day|
          day >= published - SIGNUP_WINDOW && day < published
        end,
        after: days.count do |day|
          day >= published && day < published + SIGNUP_WINDOW
        end,
        complete: published + SIGNUP_WINDOW - 1 < @today
      )
    end
  end

  # An entry has no earlier twin, so a period's entries are judged against
  # what an entry of the period before brought in; nil without one. Only
  # weeks that are over count, so a week still running doesn't read as a drop.
  def average_signups_after(within)
    rows = signups_around_entries(within).select(&:complete)
    rows.sum(&:after).fdiv(rows.size) if rows.any?
  end

  # Undelivered is what's still failed, since a resend that gets through
  # clears it. Not split by country, as a send goes to the whole list.
  def sends(within = period)
    bucket = ChartGranularity::BUCKETS.fetch(sends_by.to_s)
    entries = within.apply_times(FeedEntry, :notified_at)
                .only(:notified_at, :notified_count, :notification_failures)
                .to_a
    grouped = entries.group_by do |entry|
      bucket.(entry.notified_at.in_time_zone.to_date)
    end

    open = within.covered.to_set(&bucket)
    (within.from..within.to).map(&bucket).uniq.map do |start|
      next Sends.new(start: start) unless open.include?(start)

      sent = grouped.fetch(start, [])
      Sends.new(
        start: start,
        sent: sent.sum { |entry| entry.notified_count.to_i },
        undelivered: sent.sum { |entry| entry.notification_failures.size }
      )
    end
  end

  # By the error's class, as its message usually names the address, which
  # would leave no two reasons alike.
  def failure_reasons
    FeedEntry.where("notification_failures.0" => {"$exists" => true})
      .only(:notification_failures)
      .flat_map(&:notification_failures).each_with_object(Hash.new(0)) do |failure, counts|
        counts[failure["error"].to_s.split(": ").first.presence || "Unknown"] += 1
      end
  end

  def to_csv(export = EXPORTS.keys.first)
    CSV.generate do |csv|
      case export
      when "sends"
        csv << [sends_by == :day ? "Date" : "#{sends_by.to_s.capitalize} starting", "Sent", "Undelivered"]
        sends.each do |row|
          csv << [row.start.iso8601, row.sent, row.undelivered]
        end
      else
        csv << [
          "URL",
          "Title",
          "Published",
          "Sign-ups week before",
          "Sign-ups week after",
          "Change",
          "Week after complete"
        ]
        average = average_signups_after(period.previous) if period.compare?
        signups_around_entries.each do |row|
          csv << [
            row.entry.url,
            row.entry.name,
            row.entry.published_at.in_time_zone.to_date.iso8601,
            row.before,
            CompareChange.cell(row.after, average, compare: !average.nil? && row.complete),
            row.change,
            row.complete ? "Yes" : "No"
          ]
        end
      end
    end
  end

  private

  # Coded as the blog's figures code countries, so a subscriber with none
  # counts under Unknown there and here alike.
  def subscribers(code = country)
    code ? NewsletterSubscriber.from_country(code) : NewsletterSubscriber.all
  end

  def span(from, to)
    from.in_time_zone.beginning_of_day..to.in_time_zone.end_of_day
  end
end
