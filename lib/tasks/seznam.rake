# encoding: UTF-8

# Synchronous on purpose: the task's process exits when it's done, which
# would drop a job queued in memory.
report_seznam_sync = lambda do |label, result|
  puts "#{label}: #{result.summary}"
  result.errors.each { |error| warn "  #{error}" }
  exit 1 if result.failed?
end

namespace :seznam do
  desc "Copy how many pages Seznam has indexed, downloaded, redirecting and failing by day, and which (credentials seznam.api_key)"
  task sync_indexing: :environment do
    report_seznam_sync.call("Seznam indexing sync", SyncRequest.track("seznam_indexing", trigger: "rake") do
      Seznam::IndexingSyncService.call
    end)
  end

  desc "Ask Seznam whether each sitemap page is in its index, about six minutes for 500 pages (credentials seznam.api_key)"
  task sync_url_statuses: :environment do
    report_seznam_sync.call("Seznam URL status sync", SyncRequest.track("seznam_url_statuses", trigger: "rake") do
      # Only noise in the scheduled run's logs.
      progress = ->(done, total) { puts "  #{done}/#{total}" } if $stdout.tty?
      Seznam::UrlStatusSyncService.call(progress: progress)
    end)
  end

  desc "Ask Seznam to reindex the pages changed since it last crawled them, at most 100 (credentials seznam.api_key, with write access)"
  task submit_reindex: :environment do
    report_seznam_sync.call("Seznam reindex submission", SyncRequest.track("seznam_reindex_submission", trigger: "rake") do
      Seznam::ReindexSubmitService.call
    end)
  end
end
