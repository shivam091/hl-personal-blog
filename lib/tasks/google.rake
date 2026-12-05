# encoding: UTF-8

namespace :google do
  namespace :search_console do
    desc "Create and update Search Console stats for the last N days (default: from the first day not yet final, credentials google.*): bin/rails 'google:search_console:sync[days]'"
    task :sync, [:days] => :environment do |_task, args|
      days = args[:days].presence ||
               Google::SearchConsole::SyncService.unsettled_days
      SyncTask.run("Search Console sync", "search_console_performance", **SyncRequest.range(days)) do
        Google::SearchConsole::SyncService.call(days: days)
      end
    end

    desc "Copy how Search Console last processed each submitted sitemap (credentials google.*)"
    task sync_sitemaps: :environment do
      SyncTask.run("Search Console sitemaps sync", "search_console_sitemaps") do
        Google::SearchConsole::SitemapSyncService.call
      end
    end

    desc "Submit the blog's sitemap to Search Console, then copy how it was processed (credentials google.*, blog.url)"
    task submit_sitemap: :environment do
      SyncTask.run("Sitemap submission", "sitemap_submission") do
        Google::SearchConsole::SitemapSubmitService.call
      end
    end

    desc "Inspect up to N sitemap pages with URL Inspection, least recently inspected first (default every page in the sitemap, credentials google.*): bin/rails 'google:search_console:inspect_urls[limit]'"
    task :inspect_urls, [:limit] => :environment do |_task, args|
      # A count, so the sync request shows the scope and a resync repeats it.
      limit = (args[:limit].presence || SitemapPage.in_sitemap.count).to_i
      SyncTask.run("URL inspection sync", "url_inspections", limit: limit) do
        Google::SearchConsole::UrlInspectionSyncService.call(limit: limit)
      end
    end

    desc "Inspect feed entries published in the last 30 days that Google hasn't indexed, if new or not inspected for 3 days (credentials google.*)"
    task inspect_new_entries: :environment do
      SyncTask.run("New entry URL inspection", "url_inspections") do
        Google::SearchConsole::UrlInspectionSyncService.new.inspect_new_entries
      end
    end
  end

  namespace :page_speed do
    desc "Run PageSpeed Insights on up to N pages, least recently tested first (default every page, credentials google.api_key): bin/rails 'google:page_speed:sync[limit]'"
    task :sync, [:limit] => :environment do |_task, args|
      # A count, so the sync request shows the scope and a resync repeats it.
      limit = (args[:limit].presence || Google::PageSpeed::SyncService.page_count).to_i
      SyncTask.run("PageSpeed sync", "page_speed", limit: limit) do
        Google::PageSpeed::SyncService.call(limit: limit)
      end
    end
  end

  namespace :safe_browsing do
    desc "Check every outbound link readers have clicked against Google Safe Browsing"
    task sync: :environment do
      SyncTask.run("Safe Browsing sync", "safe_browsing") do
        Google::SafeBrowsing::SyncService.call
      end
    end
  end

  namespace :recaptcha do
    desc "Create and update daily reCAPTCHA score stats for every day Google still holds (credentials google.*, recaptcha.site_key)"
    task sync: :environment do
      SyncTask.run("reCAPTCHA metrics sync", "recaptcha_metrics") do
        Google::Recaptcha::MetricsSyncService.call
      end
    end
  end
end

# The views Search Console's reports read through are made with the indexes,
# so a new database, such as Google's own, has them from its first deploy.
Rake::Task["db:mongoid:create_indexes"].enhance do
  Google::SearchConsole::Bucketed.create_views
end
