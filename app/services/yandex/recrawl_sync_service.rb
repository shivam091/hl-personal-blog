# encoding: UTF-8

module Yandex
  # Yandex answers a request hours or days after taking it, so what came of
  # each is read back later, along with any made on Webmaster itself.
  class RecrawlSyncService
    extend Callable

    PAGE_SIZE = 100
    # Older ones were settled by the runs before.
    MAX_TASKS = 500

    def initialize(options = {})
      options.assert_valid_keys(:client)
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/recrawls") do
        listed = tasks
        # At once, since a lookup each would be a query per request.
        stored = RecrawlRequest.where(:task_id.in => listed.map do |task|
          task["task_id"]
        end).index_by(&:task_id)
        listed.each do |task|
          save(stored[task["task_id"]] || RecrawlRequest.new(task_id: task["task_id"]), task, result)
        end
      rescue ApiClient::Error => e
        result.errors << "Yandex re-crawl requests: #{e.message}"
      end
      result.errors << "Yandex re-crawl requests: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    # Until a page comes back empty, as Yandex gives no count and doesn't say
    # how many it allows a page.
    def tasks
      found = []
      while found.size < MAX_TASKS
        batch = Array(@client.get("recrawl/queue", offset: found.size, limit: PAGE_SIZE)["tasks"])
        break if batch.empty?

        found.concat(batch)
      end
      found.uniq { |task| task["task_id"] }
    end

    def save(request, task, result)
      request.assign_attributes(
        url: task["url"],
        state: task["state"],
        requested_at: ApiClient.parse_time(task["added_time"])&.floor(3) || request.requested_at
      )
      unless request.new_record? || request.changed?
        return result.unchanged += 1
      end

      outcome = request.new_record? ? :created : :updated
      if request.save
        result[outcome] += 1
      else
        result.errors << "#{task["url"]}: #{request.errors.full_messages.to_sentence}"
      end
    end
  end
end
