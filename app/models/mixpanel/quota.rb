# encoding: UTF-8

module Mixpanel
  # Mixpanel says nothing of what's left of its limits until it refuses a
  # request, so what this app has asked of it is counted from the calls it
  # recorded, against the limits Mixpanel publishes for the project.
  # https://docs.mixpanel.com/docs/export-methods#rate-limits
  class Quota
    Limit = Struct.new(
      :label,
      :limit,
      :used,
      :window,
      :note,
      keyword_init: true
    ) do
      def share = used.fdiv(limit)
      def low? = share >= LOW_SHARE
    end

    EXPORT_PER_HOUR = 60
    EXPORT_PER_SECOND = 3
    APP_PER_HOUR = 60
    # Short of the limit, since Mixpanel counts the whole project's queries
    # where this app sees only its own, and a retry spends one more than planned.
    LOW_SHARE = 0.8

    def calls(since)
      ExternalCall.where(service: "Mixpanel", :created_at.gte => since)
    end

    def limits(now: Time.current)
      hour = calls(1.hour.ago(now)).to_a
      exports = hour.select { |call| call.url.include?(Client::EXPORT_PATH) }
      busiest_second = calls(1.day.ago(now)).select do |call|
        call.url.include?(Client::EXPORT_PATH)
      end
        .group_by { |call| call.created_at.to_i }.values.map(&:size).max.to_i
      [
        Limit.new(
          label: "Export queries per hour",
          limit: EXPORT_PER_HOUR,
          used: exports.size,
          window: "last hour",
          note: "One per day synced, and one more for each retry."
        ),
        Limit.new(
          label: "Export queries per second",
          limit: EXPORT_PER_SECOND,
          used: busiest_second,
          window: "busiest second today",
          note: "Days are synced one after another, so this stays at one."
        ),
        Limit.new(
          label: "App API requests per hour",
          limit: APP_PER_HOUR,
          used: hour.size - exports.size,
          window: "last hour",
          note: "Annotations and event descriptions."
        )
      ]
    end

    def exports_left(now: Time.current)
      used = calls(1.hour.ago(now)).where(url: /#{Regexp.escape(Client::EXPORT_PATH)}/).count
      [(EXPORT_PER_HOUR * LOW_SHARE).floor - used, 0].max
    end

    # Refusals and failures, which Mixpanel's limits show up as.
    def refusals(since: 7.days.ago)
      calls(since).where(:status.in => [429, *Client::RETRY_STATUSES, nil]).order(created_at: :desc).limit(50).to_a
        .select { |call| call.status.nil? || call.status >= 400 }
    end

    def daily_calls(days: 14, today: Date.current)
      counts = calls((today - (days - 1)).beginning_of_day).pluck(:created_at, :status).group_by do |time, _|
        time.to_date
      end
      ((today - (days - 1))..today).map do |date|
        list = counts.fetch(date, [])
        [
          date,
          list.size,
          list.count { |_, status| status.nil? || status >= 400 }
        ]
      end
    end
  end
end
