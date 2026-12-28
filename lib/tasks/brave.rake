# encoding: UTF-8

namespace :brave do
  desc "Look for each sitemap page in Brave Search not checked in the last week, as far as the month's free searches go (credentials brave.api_key)"
  # Synchronous on purpose: the task's process exits when it's done, which
  # would drop a job queued in memory.
  task sync_index: :environment do
    result = SyncRequest.track("brave_index", trigger: "rake") { Brave::IndexSyncService.call }
    puts "Brave index sync: #{result.summary}"
    result.errors.each { |error| warn "  #{error}" }
    exit 1 if result.failed?
  end
end
