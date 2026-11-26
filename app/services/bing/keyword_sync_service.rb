# encoding: UTF-8

module Bing
  # Asks after the queries the blog already shows for, as those are the
  # ones worth knowing the reach of; Bing answers a keyword at a time.
  # Each answer is every week Bing keeps, so each run copies all of it again.
  class KeywordSyncService
    extend Callable

    MAX_KEYWORDS = 10
    # The blog is on an .in domain and written in English, so India is its
    # home market; Bing counts searches per market.
    COUNTRY = "in"
    LANGUAGE = "en-IN"
    # Ten calls a minute, since Bing answered ThrottleHost after about 18
    # back to back.
    PAUSE = 6
    THROTTLED = "Bing keyword stats: Bing is throttling calls, so the rest wait for the next run"

    def initialize(options = {})
      options.assert_valid_keys(:client, :keywords, :country, :language, :pause)
      @client = options.fetch(:client) { ApiClient.new }
      @keywords = options.fetch(:keywords) do
        Stat.top(:query, limit: MAX_KEYWORDS)
      end
      @country = options.fetch(:country, COUNTRY)
      @language = options.fetch(:language, LANGUAGE)
      @pause = options.fetch(:pause, PAUSE)
    end

    def call
      result = SyncResult.empty
      unless @client.configured?
        return result.tap { result.errors << ApiClient::NOT_CONFIGURED }
      end

      synced = SyncLock.hold("bing/keywords") do
        @keywords.each_with_index do |keyword, index|
          sleep(@pause) if index.positive? && @pause.positive?
          KeywordStat.sync(rows(keyword), result)
        rescue ApiClient::Error => e
          break result.errors << THROTTLED if e.throttled?

          result.errors << "Bing keyword stats of \"#{keyword}\": #{e.message}"
        end
      end
      result.errors << "Bing keyword stats: another sync is already running, so this one was skipped" unless synced
      result
    end

    private

    # Kept under the keyword asked about, so its weeks stay together however
    # Bing spells it back.
    def rows(keyword)
      Array(@client.get("GetKeywordStats", q: keyword, country: @country, language: @language)).filter_map do |entry|
        date = ApiClient.parse_date(entry["Date"])
        next unless date

        {
          date: date,
          query: keyword,
          country: @country,
          language: @language,
          impressions: entry["Impressions"].to_i,
          broad_impressions: entry["BroadImpressions"].to_i
        }
      end
    end
  end
end
