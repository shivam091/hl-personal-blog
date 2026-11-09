# encoding: UTF-8

module Google
  module SearchConsole
    # Through Search Console, since Google's sitemap ping endpoint is gone
    # (retired in 2023). Resubmitting an unchanged sitemap does no harm, so
    # there's no need to detect whether anything is new first.
    # Submitting is a write, so it needs the full webmasters scope.
    class SitemapSubmitService
      extend Callable

      SCOPE = "https://www.googleapis.com/auth/webmasters"
      SUBMIT_URL = "https://searchconsole.googleapis.com/webmasters/v3/sites/%{site}/sitemaps/%{sitemap}"

      def initialize(options = {})
        @site = options.fetch(:site) do
          Rails.application.credentials.dig(:google, :search_console_site)
        end
        @sitemap = options.fetch(:sitemap) { Blog.sitemap_url }
        @client = options.fetch(:client) { ApiClient.new(scope: SCOPE) }
        @refresh = options.fetch(:refresh, SitemapSyncService)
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
        if @sitemap.blank?
          return result.tap do
            result.errors << "No sitemap configured (credentials blog.url)"
          end
        end

        @client.put(format(SUBMIT_URL, site: ERB::Util.url_encode(@site), sitemap: ERB::Util.url_encode(@sitemap)))
        result.updated += 1
        # So the sitemap shows as pending straight away. A refresh that
        # fails doesn't undo the submission, so its errors are only noted.
        result.errors.concat(@refresh.call.errors) if @refresh
        result
      rescue ApiClient::Error => e
        result.errors << "Sitemap submission: #{e.message}"
        result
      end
    end
  end
end
