# encoding: UTF-8

module Seznam
  class IndexingSyncService
    extend Callable

    # "doc_count" isn't in Seznam's docs, but is what it now sends in place
    # of "downloaded".
    HISTORY_FIELDS = {
      indexed: %w[indexed],
      downloaded: %w[doc_count downloaded],
      redirected: %w[redirected],
      failed: %w[error]
    }.freeze
    CURRENT_FIELDS = {
      indexed: "index",
      downloaded: "doc_count",
      redirected: "redirect",
      failed: "error"
    }.freeze

    def initialize(options = {})
      options.assert_valid_keys(:client, :today)
      @client = options.fetch(:client) { ApiClient.new }
      @today = options.fetch(:today) { Date.current }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("seznam/indexing") do
        documents = @client.get("web/documents")
        history = @client.get("web/documents-history")
        if documents.blank? && history.blank?
          next result.errors << "Seznam indexing: #{ApiClient::NOT_READY}"
        end

        IndexDay.sync(days(Array(history), documents || {}), result)
        SampleUrl::KINDS.each_key do |kind|
          sync_samples(kind, documents[kind], result)
        end if documents
      rescue ApiClient::Error => e
        result.errors << "Seznam indexing: #{e.message}"
      end
      result.errors << "Seznam indexing: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    # Seznam doesn't work the history out every day, while the counts given
    # with the lists are current, so today's come from those.
    def days(history, documents)
      rows = history.filter_map do |day|
        date = ApiClient.parse_date(day["date"])
        counts = day["counts"] || {}
        {
          date: date,
          **HISTORY_FIELDS.transform_values do |names|
            counts.values_at(*names).compact.first
          end.compact
        } if date
      end.index_by { |row| row[:date] }

      today = CURRENT_FIELDS.transform_values do |name|
        documents.dig(name, "count")
      end.compact
      rows[@today] = (rows[@today] || {date: @today}).merge(today) if today.any?
      rows.values
    end

    # A count with no addresses under it is a hiccup rather than a list that
    # emptied, and clearing on it would lose them all.
    def sync_samples(kind, group, result)
      return if group.nil?

      urls = Array(group["urls"]).uniq
      return if urls.empty? && group["count"].to_i.positive?

      stored = SampleUrl.where(kind: kind).pluck(:url)
      (urls - stored).each do |url|
        SampleUrl.create!(kind: kind, url: url, first_seen_on: @today)
      end
      SampleUrl.where(kind: kind, :url.nin => urls).delete_all
      result.created += (urls - stored).size
      result.unchanged += (urls & stored).size
    end
  end
end
