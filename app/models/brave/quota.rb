# encoding: UTF-8

module Brave
  # Brave has no endpoint for the credit left, so searches are counted here
  # against what its monthly credit pays for. Kept apart from the external
  # calls, which are cleared every week.
  class Quota
    include Mongoid::Document

    store_in collection: "brave_quotas"

    # What the $5 of free credit buys at $5 per 1,000, so a sync never spends
    # money unless a larger figure is set.
    FREE_SEARCHES = 1_000

    # In UTC, as Brave counts its months.
    field :_id, type: String, overwrite: true
    field :searches, type: Integer, default: 0
    # Only some plans have a monthly limit of their own, and it can run out
    # before the free searches do.
    field :plan_limit, type: Integer
    field :plan_left, type: Integer
    field :checked_at, type: Time
    field :problem, type: String

    class << self
      def current
        where(_id: month).first || new(_id: month)
      end

      def month
        Time.now.utc.strftime("%Y-%m")
      end

      def allowance
        Rails.application.credentials.dig(:brave, :monthly_searches).presence&.to_i || FREE_SEARCHES
      end

      # Incremented in the database, so a check made during a sync isn't lost.
      def count_search(headers)
        limit, left = %w[X-RateLimit-Limit X-RateLimit-Remaining].map { |name| headers[name].to_s.split(",")[1]&.to_i }
        plan = limit.to_i.positive? ? {plan_limit: limit, plan_left: left} : {plan_limit: nil, plan_left: nil}
        where(_id: month).find_one_and_update({"$inc" => {searches: 1}, "$set" => plan}, upsert: true)
      end

      # A real search, as only its answer says whether the key and credit
      # still work.
      def check(client: ApiClient.new)
        problem = client.setup_problem
        unless problem
          begin
            client.search("site:#{Blog.host}", count: 1)
          rescue ApiClient::Error => e
            problem = e.message
          end
        end
        where(_id: month).find_one_and_update({"$set" => {checked_at: Time.current, problem: problem}}, upsert: true)
        current
      end
    end

    def left
      [self.class.allowance - searches, plan_left].compact.min.clamp(0..)
    end

    # In the app's own time zone, so it reads like every other date.
    def renews_at
      Time.now.utc.next_month.beginning_of_month.in_time_zone
    end
  end
end
