# encoding: UTF-8

namespace :consent do
  desc "Snapshot the last few days' views against Mixpanel's, with what the gap is put down to"
  task snapshot: :environment do
    puts "Consent snapshots written: #{ConsentSnapshotJob.perform_now(trigger: "rake")}"
  end

  # Without a first date it starts at the earliest day stored, so every day still holding GA's figure is redone.
  desc "Snapshot every day from one date to another (ISO dates; the first defaults to the earliest snapshot, the second to yesterday)"
  task :backfill, [:from, :to] => :environment do |_, args|
    first = ConsentSnapshot.order(day: :asc).only(:day).first&.date
    abort "Usage: bin/rails consent:backfill[2026-10-01,2026-10-31]" if args[:from].blank? && first.nil?

    from = args[:from].present? ? Date.iso8601(args[:from]) : first
    to = args[:to].present? ? Date.iso8601(args[:to]) : Date.current - 1
    abort "From must not be after to" if from > to

    puts "Consent snapshots written: #{ConsentSnapshotJob.perform_now(from: from, to: to, trigger: "rake")}"
  end
end
