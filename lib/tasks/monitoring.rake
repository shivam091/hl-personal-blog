# encoding: UTF-8

namespace :monitoring do
  desc "Delete old request logs, external calls and sync requests"
  task clear: :environment do
    MonitoringReview.clear.each do |name, count|
      puts "Cleared #{count} #{name.to_s.tr("_", " ")}"
    end
  end

  desc "Mask keys and tokens in the URLs stored in the errors of external calls, sync requests, PageSpeed tests and Bing checks"
  task redact: :environment do
    puts "Redacted #{ExternalCall.redact_stored} external calls and #{SyncRequest.redact_stored} sync requests"
    [Google::PageSpeed::Result, Google::PageSpeed::ResultHistory, Bing::UrlInfo, Bing::UrlSubmission].each do |model|
      puts "Redacted #{ExternalCall.redact_stored(model)} in #{model.model_name.human(count: 2)}"
    end
  end
end
