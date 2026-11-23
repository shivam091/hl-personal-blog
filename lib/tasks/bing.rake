# encoding: UTF-8

# Synchronous on purpose: the task's process exits when it's done, which
# would drop a job queued in memory.
report_bing_sync = lambda do |label, result|
  puts "#{label}: #{result.summary}"
  result.errors.each { |error| warn "  #{error}" }
  exit 1 if result.failed?
end

namespace :bing do
  desc "Copy every day of search performance Bing keeps: the site's daily totals, pages and queries (credentials bing.api_key)"
  task sync: :environment do
    report_bing_sync.call("Bing performance sync", SyncRequest.track("bing_performance", trigger: "rake") do
      Bing::PerformanceSyncService.call
    end)
  end

  desc "Ask Bing what it knows of up to N crawled pages, never-checked ones first, then the stalest (default 100, credentials bing.api_key): bin/rails 'bing:inspect_urls[limit]'"
  task :inspect_urls, [:limit] => :environment do |_task, args|
    limit = (args[:limit].presence || Bing::UrlInfoSyncService::DEFAULT_LIMIT).to_i
    report_bing_sync.call("Bing URL inspection sync", SyncRequest.track("bing_url_inspections", trigger: "rake", limit: limit) do
      Bing::UrlInfoSyncService.call(limit: limit)
    end)
  end

  desc "Submit pages through Bing's URL Submission API, as many as today's quota allows (credentials bing.api_key): " \
       "bin/rails 'bing:submit_urls[https://harshal-ladhe.in/a https://harshal-ladhe.in/b]', or none for the pages waiting"
  task :submit_urls, [:urls] => :environment do |_task, args|
    urls = args[:urls].to_s.split.presence
    report_bing_sync.call("Bing URL submission", SyncRequest.track("bing_url_submission", trigger: "rake", limit: urls&.size) do
      Bing::UrlSubmitService.call(urls: urls)
    end)
  end

  desc "Copy how Bing Webmaster Tools last read each submitted sitemap (credentials bing.api_key)"
  task sync_sitemaps: :environment do
    report_bing_sync.call("Bing sitemaps sync", SyncRequest.track("bing_sitemaps", trigger: "rake") do
      Bing::FeedSyncService.call
    end)
  end

  desc "Submit the blog's sitemap to Bing Webmaster Tools, then copy how it was read (credentials bing.api_key, blog.url)"
  task submit_sitemap: :environment do
    report_bing_sync.call("Bing sitemap submission", SyncRequest.track("bing_sitemap_submission", trigger: "rake") do
      Bing::FeedSubmitService.call
    end)
  end
end
