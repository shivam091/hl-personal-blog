# encoding: UTF-8

namespace :index_now do
  desc "Send new and changed sitemap pages to IndexNow (credentials blog.index_now_key): " \
       "bin/rails 'index_now:submit[2026-12-01]' for pages changed or removed on or after a day, 'index_now:submit[all]' for every page in the sitemap"
  task :submit, [:since] => :environment do |_task, args|
    every = args[:since] == "all"
    since = Date.iso8601(args[:since]) if args[:since].present? && !every
    SyncTask.run("IndexNow", "index_now", from_date: since) do
      IndexNowSubmitService.call(pages: Bing::IndexNowPage.pages_for(since: since, every: every))
    end
  rescue Date::Error
    abort "Not a date: #{args[:since]} (use YYYY-MM-DD or all)"
  end
end
