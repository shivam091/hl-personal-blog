# encoding: UTF-8

module Seznam
  class ReindexSubmitService
    extend Callable

    # A paced call each, so more at once would hold the job up for too long.
    MAX_URLS = 100
    DAILY_LIMIT = 500
    MAX_FAILURES = 3
    LIMIT_REACHED = 429

    class << self
      # Seznam doesn't say what's left, nor when its day starts, so the last
      # 24 hours' requests are counted here, refused ones too.
      def left
        [DAILY_LIMIT - ReindexRequest.where(:requested_at.gt => 24.hours.ago).count, 0].max
      end
    end

    # URLs are optional because a resync from Sync requests has none to give,
    # and would otherwise send nothing.
    def initialize(options = {})
      options.assert_valid_keys(:urls, :client)
      @urls = options[:urls]
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      submitted = SyncLock.hold("seznam/reindex_submission") do
        urls = (@urls || ReindexRequest.waiting_urls.first(MAX_URLS)).uniq
        next if urls.empty?

        left = self.class.left
        next result.errors << "Seznam's daily reindex limit is used up, so nothing was sent. Try again tomorrow." if left.zero?

        if urls.size > left
          result.errors << "Seznam's daily limit allows #{left} more, so #{urls.size - left} of #{urls.size} weren't sent. Send them tomorrow."
        end
        submit_all(urls.first(left), result)
      end
      result.errors << "Seznam reindex requests: another run is already going, so this one was skipped" unless submitted
      result
    end

    private

    def submit_all(urls, result)
      failures = 0
      urls.each_with_index do |url, index|
        @client.post("web/document/reindex", url: url)
        ReindexRequest.create!(
          url: url,
          state: ReindexRequest::SENT,
          requested_at: Time.current
        )
        result.created += 1
        failures = 0
      rescue ApiClient::Error => e
        rest = urls.size - index
        break result.errors << "Seznam's reindex limit was reached, so #{rest} of #{urls.size} weren't sent. Send them later." if e.status == LIMIT_REACHED

        ReindexRequest.create!(
          url: url,
          state: ReindexRequest::REFUSED,
          requested_at: Time.current,
          error: e.message
        )
        result.errors << "#{url}: #{e.message}"
        failures += 1
        if failures == MAX_FAILURES && rest > 1
          break result.errors << "Stopped after #{MAX_FAILURES} failures in a row, with #{rest - 1} left unsent"
        end
      end
    end
  end
end
