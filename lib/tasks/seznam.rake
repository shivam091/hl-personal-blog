# encoding: UTF-8

namespace :seznam do
  desc "Copy how many pages Seznam has indexed, downloaded, redirecting and failing by day, and which (credentials seznam.api_key)"
  task sync_indexing: :environment do
    SyncTask.run("Seznam indexing sync", "seznam_indexing") do
      Seznam::IndexingSyncService.call
    end
  end

  desc "Ask Seznam whether each sitemap page is in its index, about six minutes for 500 pages (credentials seznam.api_key)"
  task sync_url_statuses: :environment do
    SyncTask.run("Seznam URL status sync", "seznam_url_statuses") do
      # Only noise in the scheduled run's logs.
      progress = ->(done, total) { puts "  #{done}/#{total}" } if $stdout.tty?
      Seznam::UrlStatusSyncService.call(progress: progress)
    end
  end

  desc "Ask Seznam to reindex the pages changed since it last crawled them, at most 100 (credentials seznam.api_key, with write access)"
  task submit_reindex: :environment do
    SyncTask.run("Seznam reindex submission", "seznam_reindex_submission") do
      Seznam::ReindexSubmitService.call
    end
  end
end
