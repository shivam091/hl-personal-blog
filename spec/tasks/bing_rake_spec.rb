# encoding: UTF-8

require "rails_helper"
require "rake"

RSpec.describe "bing rake tasks" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  def run(name, *args)
    task = Rake::Task[name]
    task.reenable
    task.invoke(*args)
  end

  describe "bing:inspect_urls" do
    before do
      3.times do |index|
        SitemapPage.create!(
          url: "https://example.com/post/#{index}",
          last_modified_at: Time.utc(2026, 12, 1)
        )
      end
      SitemapPage.create!(
        url: "https://example.com/post/gone",
        last_modified_at: Time.utc(2026, 12, 1),
        removed_from_sitemap_at: Time.utc(2026, 12, 2)
      )
      allow(Bing::UrlInfoSyncService).to receive(:call) { SyncResult.empty }
    end

    it "asks about every page in the sitemap, and records how many" do
      expect { run("bing:inspect_urls") }.to output(/Bing URL inspection sync/).to_stdout

      expect(Bing::UrlInfoSyncService).to have_received(:call).with(hash_including(limit: 3))
      expect(SyncRequest.latest("bing_url_inspections").limit).to eq(3)
    end

    it "asks about only as many as given" do
      expect { run("bing:inspect_urls", "2") }.to output(/Bing URL inspection sync/).to_stdout

      expect(Bing::UrlInfoSyncService).to have_received(:call).with(hash_including(limit: 2))
    end
  end
end
