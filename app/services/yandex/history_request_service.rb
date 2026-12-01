# encoding: UTF-8

module Yandex
  # Asks for extended exports, which reach far further back than the two
  # weeks the usual reports do. A page for a day costs one request.
  class HistoryRequestService
    FREE_A_DAY = 100
    # Yandex caps the days and pages of one export together at 100.
    MOST_DAYS = 50
    MOST_PAGES = 50

    Quota = Struct.new(:left, :error, keyword_init: true)

    class << self
      def quota(client: ApiClient.new)
        problem = client.setup_problem
        problem ? Quota.new(error: problem) : Quota.new(left: new(client: client).left)
      rescue ApiClient::Error => e
        Quota.new(error: e.message)
      end
    end

    def initialize(client: ApiClient.new)
      @client = client
    end

    # Only the free ones, which have no tariff, so nothing here can run up a
    # bill.
    def left
      @left ||= Array(@client.get("pro/limits")["limits"])
        .select { |limit| limit["feature"] == "PRO_SERP" && limit["tariff_id"].nil? }.sum { |limit| limit["remaining"].to_i }
    end

    # Newest days first, as they're the likeliest to have figures. Returns how
    # many requests it spent.
    def ask(paths, days)
      days = days.map(&:iso8601).select { |day| available.include?(day) }.sort.reverse
      days.each_slice(MOST_DAYS).sum do |some_days|
        paths.each_slice(MOST_PAGES).sum { |some_paths| ask_within(some_paths, some_days) }
      end
    end

    private

    def ask_within(paths, days)
      days = days.first(left)
      return 0 if days.empty?

      fitting = paths.first(left / days.size)
      answer = @client.post("pro/serp/queries/download/", dates: days, paths: fitting, region_ids: [], use_pro_tariff: "false")
      HistoryExport.create!(task_id: answer["task_id"], paths: fitting, days: days, requested_at: Time.current)
      spent = fitting.size * days.size
      @left -= spent
      spent
    end

    # Some days are never offered, and one of them refuses the whole export.
    def available
      @available ||= Array(@client.get("pro/serp/dates")["dates"]).to_set
    end
  end
end
