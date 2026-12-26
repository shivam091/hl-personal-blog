# encoding: UTF-8

# Synchronous on purpose: the task's process exits when it's done, which
# would drop a job queued in memory.
report_yandex_sync = lambda do |label, result|
  puts "#{label}: #{result.summary}"
  result.errors.each { |error| warn "  #{error}" }
  exit 1 if result.failed?
end

namespace :yandex do
  desc "Connect this environment to Yandex Webmaster (credentials yandex.client_id and yandex.client_secret): " \
       "run without a code for the address that gives one, then bin/rails 'yandex:connect[code]' within 10 minutes"
  task :connect, [:code] => :environment do |_task, args|
    oauth = Yandex::OauthClient.new
    abort Yandex::OauthClient::NOT_CONFIGURED unless oauth.configured?

    code = args[:code].to_s.strip
    if code.empty?
      puts "Open this signed in to the Yandex account the site is verified in, then run", "bin/rails 'yandex:connect[code]' with the code it shows:", "",
        "  #{oauth.authorize_url}"
      next
    end

    token = Yandex::OauthToken.store(oauth.exchange(code))
    puts "Connected #{Rails.env}#{" until #{token.expires_at.to_date.iso8601}, renewed before then by the syncs" if token.expires_at}."
    puts "Site: #{Yandex::ApiClient.new.host["host_id"]}"
  rescue Yandex::ApiClient::Error => e
    abort e.message
  end

  desc "Copy the site's daily totals, and the last two weeks of pages, queries and countries, from Yandex search (run yandex:connect first)"
  task sync: :environment do
    report_yandex_sync.call("Yandex performance sync", SyncRequest.track("yandex_performance", trigger: "rake") do
      Yandex::PerformanceSyncService.call
    end)
  end

  desc "Work out whether each sitemap page is in Yandex search, excluded and why, or only crawled (run yandex:connect first)"
  task sync_url_statuses: :environment do
    report_yandex_sync.call("Yandex URL status sync", SyncRequest.track("yandex_url_statuses", trigger: "rake") do
      Yandex::UrlStatusSyncService.call
    end)
  end

  desc "Copy how many pages Yandex has in search, how its crawling went, the problems it finds and who links to the site (run yandex:connect first)"
  task sync_site_health: :environment do
    report_yandex_sync.call("Yandex site health sync", SyncRequest.track("yandex_site_health", trigger: "rake") do
      Yandex::SiteHealthSyncService.call
    end)
  end

  desc "Copy how Yandex last read each sitemap (run yandex:connect first)"
  task sync_sitemaps: :environment do
    report_yandex_sync.call("Yandex sitemaps sync", SyncRequest.track("yandex_sitemaps", trigger: "rake") do
      Yandex::SitemapSyncService.call
    end)
  end

  desc "Copy what came of each page Yandex was asked to crawl again (run yandex:connect first)"
  task sync_recrawls: :environment do
    report_yandex_sync.call("Yandex re-crawl requests sync", SyncRequest.track("yandex_recrawls", trigger: "rake") do
      Yandex::RecrawlSyncService.call
    end)
  end

  desc "Ask Yandex to crawl the pages changed since it last did, as many as the day's quota allows, at most 100 (run yandex:connect first)"
  task submit_recrawls: :environment do
    report_yandex_sync.call("Yandex re-crawl submission", SyncRequest.track("yandex_recrawl_submission", trigger: "rake") do
      Yandex::RecrawlSubmitService.call
    end)
  end

  desc "Add the blog's sitemap to Yandex Webmaster, or ask for a priority re-crawl of it, at most ten a month (credentials blog.url; run yandex:connect first)"
  task submit_sitemap: :environment do
    report_yandex_sync.call("Yandex sitemap submission", SyncRequest.track("yandex_sitemap_submission", trigger: "rake") do
      Yandex::SitemapSubmitService.call
    end)
  end
end
