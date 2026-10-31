# encoding: UTF-8

namespace :sitemap_pages do
  desc "Create and update sitemap pages from the blog's sitemap (credentials blog.url)"
  task sync_sitemap: :environment do
    SyncTask.run("Sitemap sync", "sitemap") { SitemapSyncService.call }
  end
end
