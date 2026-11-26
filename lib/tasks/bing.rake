# encoding: UTF-8

namespace :bing do
  desc "Copy every day of search performance Bing keeps: the site's daily totals, pages and queries (credentials bing.api_key)"
  task sync: :environment do
    SyncTask.run("Bing performance sync", "bing_performance") do
      Bing::PerformanceSyncService.call
    end
  end

  desc "Ask Bing what it knows of up to N sitemap pages, never-checked ones first, then the stalest (default every page in the sitemap, credentials bing.api_key): " \
       "bin/rails 'bing:inspect_urls[limit]'"
  task :inspect_urls, [:limit] => :environment do |_task, args|
    # A count, so the sync request shows the scope and a resync repeats it.
    limit = (args[:limit].presence || SitemapPage.in_sitemap.count).to_i
    SyncTask.run("Bing URL inspection sync", "bing_url_inspections", limit: limit) do
      # A paced batch runs for minutes, so a terminal should show it moving;
      # in the scheduled run's logs it would only be noise.
      progress = ->(done, total) { puts "  #{done}/#{total}" } if $stdout.tty?
      Bing::UrlInfoSyncService.call(limit: limit, progress: progress)
    end
  end

  desc "Submit pages through Bing's URL Submission API, as many as today's quota allows (credentials bing.api_key): " \
       "bin/rails 'bing:submit_urls[https://harshal-ladhe.in/a https://harshal-ladhe.in/b]', or none for the pages waiting"
  task :submit_urls, [:urls] => :environment do |_task, args|
    urls = args[:urls].to_s.split.presence
    SyncTask.run("Bing URL submission", "bing_url_submission", limit: urls&.size) do
      Bing::UrlSubmitService.call(urls: urls)
    end
  end

  desc "Copy how Bing Webmaster Tools last read each submitted sitemap (credentials bing.api_key)"
  task sync_sitemaps: :environment do
    SyncTask.run("Bing sitemaps sync", "bing_sitemaps") do
      Bing::FeedSyncService.call
    end
  end

  desc "Copy Bing's crawl requests, crawl errors and indexed pages for the days it gives now, keeping days it no longer has (credentials bing.api_key)"
  task sync_crawl: :environment do
    SyncTask.run("Bing crawl stats sync", "bing_crawl") do
      Bing::CrawlStatsSyncService.call
    end
  end

  desc "Keep today's copy of the pages Bing has crawl issues with, the URLs blocked in Bing and the crawl settings, which Bing keeps no history of (credentials bing.api_key)"
  task sync_crawl_issues: :environment do
    SyncTask.run("Bing crawl issues sync", "bing_crawl_issues") do
      Bing::CrawlIssueSyncService.call
    end
  end

  desc "Copy every day Bing keeps of the top queries' traffic and the pages they bring up, and the top pages' queries (credentials bing.api_key; run bing:sync first)"
  task sync_query_details: :environment do
    SyncTask.run("Bing query details sync", "bing_query_details") do
      Bing::QueryDetailSyncService.call
    end
  end

  desc "Copy Bing's weekly search volume, across all of Bing, for the blog's top queries (credentials bing.api_key; run bing:sync first)"
  task sync_keywords: :environment do
    SyncTask.run("Bing keyword stats sync", "bing_keywords") do
      Bing::KeywordSyncService.call
    end
  end

  desc "Submit the blog's sitemap to Bing Webmaster Tools, then copy how it was read (credentials bing.api_key, blog.url)"
  task submit_sitemap: :environment do
    SyncTask.run("Bing sitemap submission", "bing_sitemap_submission") do
      Bing::FeedSubmitService.call
    end
  end
end
