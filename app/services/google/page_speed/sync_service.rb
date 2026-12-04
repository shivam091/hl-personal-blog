# encoding: UTF-8

module Google
  module PageSpeed
    # Oldest result first, since each test loads the page in a real browser
    # and a run can be stopped before it reaches every page.
    class SyncService
      extend Callable

      RUN_URL = "https://www.googleapis.com/pagespeedonline/v5/runPagespeed"
      # Tests started by hand run inside the web process, which a restart
      # stops, so they're kept to about an hour.
      DEFAULT_LIMIT = 100
      # Above the 32 s a page averaged, so a slow run over the whole blog
      # doesn't outlast its lock and let a second start alongside it.
      TIME_PER_PAGE = 45.seconds
      # A refused key or an exhausted quota fails every page alike, so the
      # run stops instead of spending the rest of the batch on the same error.
      MAX_CONSECUTIVE_ERRORS = 3
      CATEGORIES = {
        performance: "performance",
        accessibility: "accessibility",
        best_practices: "best-practices",
        seo: "seo"
      }.freeze
      LAB_AUDITS = {
        lab_lcp_ms: "largest-contentful-paint",
        lab_cls: "cumulative-layout-shift",
        lab_tbt_ms: "total-blocking-time",
        lab_fcp_ms: "first-contentful-paint",
        lab_speed_index_ms: "speed-index"
      }.freeze
      FIELD_METRICS = {
        field_lcp_ms: "LARGEST_CONTENTFUL_PAINT_MS",
        field_inp_ms: "INTERACTION_TO_NEXT_PAINT",
        field_cls: "CUMULATIVE_LAYOUT_SHIFT_SCORE"
      }.freeze

      class << self
        def page_count(...)
          new(...).page_count
        end
      end

      def initialize(options = {})
        options.assert_valid_keys(:limit, :client, :home)
        @limit = options.fetch(:limit, DEFAULT_LIMIT).to_i.clamp(1..)
        @client = options.fetch(:client) { KeyClient.new }
        @home = options.fetch(:home) { "#{Blog.url}/" }
      end

      def call
        result = SyncResult.empty
        unless @client.configured?
          return result.tap { result.errors << KeyClient::NOT_CONFIGURED }
        end

        # Locked, so two runs don't spend the quota testing the same pages.
        synced = SyncLock.hold("google/page_speed", ttl: [SyncLock::TTL, @limit * TIME_PER_PAGE].max) do
          consecutive_errors = 0
          urls_due.each do |url|
            Result::STRATEGIES.each { |strategy| test(url, strategy, result) }
            consecutive_errors = 0
          rescue KeyClient::Error => e
            result.errors << "PageSpeed of #{url}: #{e.message}"
            break if (consecutive_errors += 1) >= MAX_CONSECUTIVE_ERRORS
          end
        end
        unless synced
          result.errors << "PageSpeed: another sync is already running, so this one was skipped"
        end
        result
      end

      def page_count
        candidate_urls.size
      end

      private

      # Never-tested first, then the stalest, so daily runs work through the
      # whole blog in turn. Sitemap pages too, since listings, tags and the
      # static pages are in no feed but are just as often landed on. By the
      # latest of a page's tests, since a failed first one stops the second,
      # whose old date would keep the page first in line.
      def urls_due
        urls = candidate_urls
        tested = Result.where(:url.in => urls)
                  .group_by(&:url)
                  .transform_values do |results|
                    results.filter_map(&:fetched_at).max
                  end
        urls.sort_by do |url|
          [tested[url] ? 1 : 0, tested[url] || Time.at(0), url]
        end.first(@limit)
      end

      # Only the blog's own pages, since a crawl report can list other hosts,
      # and not its sitemaps or files, which Lighthouse can't score. One URL
      # per page with or without its trailing slash, the first spelling
      # kept, so a page isn't tested twice a turn.
      def candidate_urls
        host = URI.parse(@home).host
        listed = SitemapPage.in_sitemap.pluck(:url).select do |url|
          uri = URI.parse(url)
          uri.host == host &&
            !File.extname(uri.path).match?(/\A\.(xml|txt|pdf|png|jpe?g|gif|svg|webp|ico|json|rss)\z/i)
        rescue URI::InvalidURIError
          false
        end
        [@home, *FeedEntry.pluck(:_id), *listed].map do |url|
          url.split("#").first
        end.uniq do |url|
          if url.end_with?("/") && URI.parse(url).path != "/"
            url.chomp("/")
          else
            url
          end
        rescue URI::InvalidURIError
          url
        end
      end

      # A failed run keeps the last good figures but is dated, so a page that
      # always fails takes its turn like the rest instead of being first in
      # line every day.
      def test(url, strategy, result)
        record = Result.find_or_initialize_by(url: url, strategy: strategy)
        response = @client.get(
          RUN_URL,
          url: url,
          strategy: strategy,
          category: CATEGORIES.values.map do |category|
            category.upcase.tr("-", "_")
          end
        )
        record.assign_attributes(attributes_from(response).merge(
          page_path: IndexCoverage.path_of(url),
          fetched_at: Time.current,
          error: nil
        ))
        save(record, result)
      rescue KeyClient::Error => e
        record.assign_attributes(
          page_path: IndexCoverage.path_of(url),
          fetched_at: Time.current,
          error: e.message
        )
        ResultHistory.record(record) if record.save
        raise
      end

      def save(record, result)
        outcome = record.new_record? ? :created : :updated
        if record.save
          ResultHistory.record(record)
          result[outcome] += 1
        else
          result.errors << "#{record.url}: #{record.errors.full_messages.to_sentence}"
        end
      end

      # CLS is given as a hundredfold integer in the field figures ("5" is
      # 0.05). A page with too few Chrome users has none of its own, so the
      # site's are taken instead and marked as such.
      def attributes_from(response)
        lighthouse = response.fetch("lighthouseResult", {})
        page = response.fetch("loadingExperience", {})
        if page["metrics"].present? && !page["origin_fallback"]
          experience = page
          source = "page"
        else
          experience = response.fetch("originLoadingExperience", {})
          source = "origin"
        end
        field = FIELD_METRICS.to_h do |attribute, metric|
          value = experience.dig("metrics", metric, "percentile")
          [attribute, value && (attribute == :field_cls ? value / 100.0 : value.to_f)]
        end
        {
          **CATEGORIES.to_h do |attribute, category|
            [attribute, lighthouse.dig("categories", category, "score")]
          end,
          **LAB_AUDITS.to_h do |attribute, audit|
            [attribute, lighthouse.dig("audits", audit, "numericValue")]
          end,
          **field,
          field_category: experience["overall_category"],
          field_source: (source if experience["metrics"].present?)
        }
      end
    end
  end
end
