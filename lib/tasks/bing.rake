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
      # A paced batch runs for minutes, so a terminal should show it moving;
      # in the scheduled run's logs it would only be noise.
      progress = ->(done, total) { puts "  #{done}/#{total}" } if $stdout.tty?
      Bing::UrlInfoSyncService.call(limit: limit, progress: progress)
    end)
  end

  desc "Copy each page's current Bing URL inspection answer into its history, dated the day it was checked, so the history starts from what Bing knew last; safe to run again: " \
       "bin/rails bing:seed_url_info_history"
  task seed_url_info_history: :environment do
    count = Bing::UrlInfoSnapshot.seed
    puts "Bing URL inspection history: #{count} #{"page".pluralize(count)} kept as of their last check"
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

  desc "Copy Bing's crawl requests, crawl errors and indexed pages for the days it keeps now, dropping days it no longer has (credentials bing.api_key)"
  task sync_crawl: :environment do
    report_bing_sync.call("Bing crawl stats sync", SyncRequest.track("bing_crawl", trigger: "rake") do
      Bing::CrawlStatsSyncService.call
    end)
  end

  desc "Keep today's copy of the pages Bing has crawl issues with, the URLs blocked in Bing and the crawl settings, which Bing keeps no history of (credentials bing.api_key)"
  task sync_crawl_issues: :environment do
    report_bing_sync.call("Bing crawl issues sync", SyncRequest.track("bing_crawl_issues", trigger: "rake") do
      Bing::CrawlIssueSyncService.call
    end)
  end

  desc "Keep today's copy of the links Bing knows of to the blog's pages, which Bing keeps no history of (credentials bing.api_key)"
  task sync_links: :environment do
    report_bing_sync.call("Bing inbound links sync", SyncRequest.track("bing_links", trigger: "rake") do
      Bing::LinkSyncService.call
    end)
  end

  desc "Copy every day Bing keeps of the top queries' traffic and the pages they bring up, and the top pages' queries (credentials bing.api_key; run bing:sync first)"
  task sync_query_details: :environment do
    report_bing_sync.call("Bing query details sync", SyncRequest.track("bing_query_details", trigger: "rake") do
      Bing::QueryDetailSyncService.call
    end)
  end

  desc "Copy Bing's weekly search volume, across all of Bing, for the blog's top queries (credentials bing.api_key; run bing:sync first)"
  task sync_keywords: :environment do
    report_bing_sync.call("Bing keyword stats sync", SyncRequest.track("bing_keywords", trigger: "rake") do
      Bing::KeywordSyncService.call
    end)
  end

  desc "Submit the blog's sitemap to Bing Webmaster Tools, then copy how it was read (credentials bing.api_key, blog.url)"
  task submit_sitemap: :environment do
    report_bing_sync.call("Bing sitemap submission", SyncRequest.track("bing_sitemap_submission", trigger: "rake") do
      Bing::FeedSubmitService.call
    end)
  end
end
