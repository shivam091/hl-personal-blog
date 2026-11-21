# encoding: UTF-8

namespace :mixpanel do
  desc "Copy Mixpanel's events for the last N days and rebuild their sessions (default 3, at most 45, credentials mixpanel.*): bin/rails 'mixpanel:sync[days]'"
  task :sync, [:days] => :environment do |_task, args|
    days = (args[:days].presence || Mixpanel::SyncService::DEFAULT_DAYS).to_i
    SyncTask.run("Mixpanel sync", "mixpanel", **SyncRequest.range(days)) do
      Mixpanel::SyncService.call(days: days)
    end
  end

  desc "Rebuild every stored Mixpanel session from its events, after a change to how sessions are put together"
  task rebuild_sessions: :environment do
    result = Mixpanel::Session.rebuild(Mixpanel::Event.distinct(:session_id))
    puts "Mixpanel sessions rebuilt#{", #{result.errors.size} failed" if result.errors.any?}"
    result.errors.each { |error| warn "  #{error}" }
    exit 1 if result.errors.any?
  end
end
