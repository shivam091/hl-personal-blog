# encoding: UTF-8

module Yandex
  # Collects the extended exports that are ready, then asks for the days from
  # before the first sync, which the usual reports no longer give.
  class HistorySyncService
    extend Callable

    # The day the blog moved to its domain, before which Yandex can have
    # nothing under it.
    LIVE_SINCE = Date.new(2026, 12, 5)
    # Yandex says a day at most, so by then it's lost rather than slow.
    GIVE_UP_AFTER = 3.days

    def initialize(options = {})
      options.assert_valid_keys(:client, :today)
      @client = options.fetch(:client) { ApiClient.new }
      @today = options.fetch(:today) { Date.current }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/history") do
        HistoryExport.pending.order(requested_at: :asc).each { |export| collect(export, result) }
        ask_for_missing
      rescue ApiClient::NotReady
        # The site's other syncs already say it's waiting.
        nil
      rescue ApiClient::Error => e
        result.errors << "Yandex older data: #{e.message}"
      end
      result.errors << "Yandex older data: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    def collect(export, result)
      answer = @client.get("pro/serp/queries/download/#{export.task_id}")
      case answer["download_status"]
      when HistoryExport::DONE then store(export, @client.download(answer["url"]), result)
      when HistoryExport::FAILED then fail_export(export, answer["error_message"] || answer["error_code"] || "Yandex gave no reason", result)
      else fail_export(export, "Yandex never finished it", result) if export.requested_at < GIVE_UP_AFTER.ago
      end
    rescue HistoryFile::Error => e
      fail_export(export, e.message, result)
    rescue ApiClient::Error => e
      # Kept to try again, unless it's been too long for Yandex to still have it.
      return fail_export(export, e.message, result) if export.requested_at < GIVE_UP_AFTER.ago

      result.errors << "Yandex older data: #{e.message}"
    end

    def store(export, text, result)
      rows = HistoryFile.new(text).rows
      ExportedRow.sync(rows, result)
      result.errors.concat(ExportedRow.add_up(rows.map { |row| row[:date] }.uniq).errors)
      export.update!(state: HistoryExport::DONE, collected_at: Time.current, row_count: rows.size, error: nil)
    end

    def fail_export(export, reason, result)
      export.update!(state: HistoryExport::FAILED, error: reason)
      result.errors << "Yandex older data: #{reason}"
    end

    # Only pages Yandex has shown, since the free requests wouldn't stretch to
    # the whole blog and any other page is likely to have nothing.
    def ask_for_missing
      first = Stat.pages.whole.min(:date)&.to_date
      return unless first

      days = (LIVE_SINCE..[first - 1, HistoryExport.newest_day(@today)].min).to_a
      asked = HistoryExport.asked
      missing = Stat.pages.distinct(:page_path).compact.group_by { |path| days.reject { |day| asked[path].include?(day.iso8601) } }
      missing.delete([])
      return if missing.empty?

      request = HistoryRequestService.new(client: @client)
      missing.each { |some_days, paths| request.ask(paths, some_days) if request.left.positive? }
    end
  end
end
