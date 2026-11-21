# encoding: UTF-8

namespace :monitoring do
  desc "Delete old request logs, external calls and sync requests"
  task clear: :environment do
    MonitoringReview.clear.each do |name, count|
      puts "Cleared #{count} #{name.to_s.tr("_", " ")}"
    end
  end
end
