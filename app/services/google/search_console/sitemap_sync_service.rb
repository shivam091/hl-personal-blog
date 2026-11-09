# encoding: UTF-8

module Google
  module SearchConsole
    # Sitemaps no longer listed are kept, since one dropping out of Search
    # Console is worth noticing rather than forgetting.
    class SitemapSyncService
      extend Callable

      LIST_URL = "https://searchconsole.googleapis.com/webmasters/v3/sites/%{site}/sitemaps"

      def initialize(options = {})
        @site = options.fetch(:site) do
          Rails.application.credentials.dig(:google, :search_console_site)
        end
        @client = options.fetch(:client) do
          ApiClient.new(scope: SyncService::SCOPE)
        end
      end

      def call
        result = SyncResult.empty
        unless @client.configured?
          return result.tap { result.errors << ApiClient::NOT_CONFIGURED }
        end
        if @site.blank?
          return result.tap do
            result.errors << "No Search Console site configured (credentials google.search_console_site)"
          end
        end

        synced = SyncLock.hold("google/search_console/sitemaps") do
          listed = @client.get(format(LIST_URL, site: ERB::Util.url_encode(@site))).fetch("sitemap", [])
          sitemaps = Sitemap.where(:path.in => listed.map do |entry|
            entry["path"]
          end).index_by(&:path)
          listed.each do |entry|
            sitemap = sitemaps[entry["path"]] ||
                        Sitemap.new(path: entry["path"])
            sync_sitemap(sitemap, entry, result)
          end
        end
        result.errors << "Search Console sitemaps: another sync is already running, so this one was skipped" unless synced
        result
      rescue ApiClient::Error => e
        result.errors << "Search Console sitemaps: #{e.message}"
        result
      end

      private

      def sync_sitemap(sitemap, entry, result)
        sitemap.assign_attributes(
          sitemap_type: entry["type"],
          pending: entry["isPending"] == true,
          sitemaps_index: entry["isSitemapsIndex"] == true,
          last_submitted_at: parse_time(entry["lastSubmitted"]),
          last_downloaded_at: parse_time(entry["lastDownloaded"]),
          # Counts come as strings, since they're 64-bit in the API.
          error_count: entry["errors"].to_i,
          warning_count: entry["warnings"].to_i,
          # "indexed" is left out: Google has deprecated it and no longer fills it.
          contents: Array(entry["contents"]).map do |content|
            {
              "type" => content["type"],
              "submitted" => content["submitted"].to_i
            }
          end
        )
        unless sitemap.new_record? || sitemap.changed?
          return result.unchanged += 1
        end

        outcome = sitemap.new_record? ? :created : :updated
        if sitemap.save
          result[outcome] += 1
        else
          result.errors << "#{sitemap.path}: #{sitemap.errors.full_messages.to_sentence}"
        end
      end

      # Truncated to the millisecond MongoDB stores, so an unchanged time isn't
      # seen as an update.
      def parse_time(value)
        Time.iso8601(value).floor(3) if value.present?
      rescue ArgumentError
        nil
      end
    end
  end
end
