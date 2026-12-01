# encoding: UTF-8

module Yandex
  # Two lists read as one: the sitemaps added in Webmaster, known at once, and
  # those the robot has found, which alone say when each was read. One no
  # longer listed is kept, since dropping out is worth noticing.
  class SitemapSyncService
    extend Callable

    # The most Yandex gives at a time, and far more than the blog has.
    LIMIT = 100

    def initialize(options = {})
      options.assert_valid_keys(:client)
      @client = options.fetch(:client) { ApiClient.new }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/sitemaps") do
        found = Hash.new { |sitemaps, url| sitemaps[url] = {} }
        list("user-added-sitemaps").each do |entry|
          found[entry["sitemap_url"]].merge!(yandex_id: entry["sitemap_id"], sources: ["WEBMASTER"], added_at: ApiClient.parse_time(entry["added_date"])&.floor(3))
        end
        list("sitemaps").each do |entry|
          sitemap = found[entry["sitemap_url"]]
          sitemap.merge!(
            yandex_id: entry["sitemap_id"],
            sources: Array(entry["sources"]) | Array(sitemap[:sources]),
            last_crawled_at: ApiClient.parse_time(entry["last_access_date"])&.floor(3),
            url_count: entry["urls_count"],
            error_count: entry["errors_count"]
          )
        end
        shared = quota(result)
        stored = Sitemap.where(:url.in => found.keys).index_by(&:url)
        found.each do |url, attributes|
          save(stored[url] || Sitemap.new(url: url), attributes.merge(shared), result) if url.present?
        end
      end
      result.errors << "Yandex sitemaps: another sync is already running, so this one was skipped" unless synced
      result
    rescue ApiClient::Error => e
      result.errors << "Yandex sitemaps: #{e.message}"
      result
    end

    private

    def list(path)
      Array(@client.get(path, limit: LIMIT)["sitemaps"])
    end

    # Only shown beside the button, so failing to read it doesn't cost the
    # sitemaps.
    def quota(result)
      info = @client.newer.get("sitemaps/recrawl")["host_sitemaps_recrawl_limit_info"] ||
               {}
      return {} unless info["monthly_limit_requests"]

      {
        recrawls_left: info["monthly_limit_requests"].to_i - info["requests_count"].to_i,
        recrawl_allowed_on: ApiClient.parse_date(info["nearest_allowed_day"])
      }
    rescue ApiClient::Error => e
      result.errors << "Yandex re-crawl limit: #{e.message}"
      {}
    end

    def save(sitemap, attributes, result)
      sitemap.assign_attributes(attributes)
      unless sitemap.new_record? || sitemap.changed?
        return result.unchanged += 1
      end

      outcome = sitemap.new_record? ? :created : :updated
      if sitemap.save
        result[outcome] += 1
      else
        result.errors << "#{sitemap.url}: #{sitemap.errors.full_messages.to_sentence}"
      end
    end
  end
end
