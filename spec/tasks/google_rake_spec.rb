# encoding: UTF-8

require "rails_helper"
require "rake"

RSpec.describe "google rake tasks" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  def run(name, *args)
    task = Rake::Task[name]
    task.reenable
    task.invoke(*args)
  end

  describe "google:search_console:inspect_urls" do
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
      allow(Google::SearchConsole::UrlInspectionSyncService).to receive(:call) {
        SyncResult.empty
      }
    end

    it "inspects every page in the sitemap, and records how many" do
      expect { run("google:search_console:inspect_urls") }.to output(/URL inspection sync/).to_stdout

      expect(Google::SearchConsole::UrlInspectionSyncService).to have_received(:call).with(hash_including(limit: 3))
      expect(SyncRequest.latest("url_inspections").limit).to eq(3)
    end

    it "inspects only as many as given" do
      expect { run("google:search_console:inspect_urls", "2") }.to output(/URL inspection sync/).to_stdout

      expect(Google::SearchConsole::UrlInspectionSyncService).to have_received(:call).with(hash_including(limit: 2))
    end
  end

  describe "google:page_speed:sync" do
    before do
      allow(Google::PageSpeed::SyncService).to receive_messages(call: SyncResult.empty, page_count: 3)
    end

    it "tests every page, and records how many" do
      expect { run("google:page_speed:sync") }.to output(/PageSpeed sync/).to_stdout

      expect(Google::PageSpeed::SyncService).to have_received(:call).with(hash_including(limit: 3))
      expect(SyncRequest.latest("page_speed").limit).to eq(3)
    end

    it "tests only as many as given" do
      expect { run("google:page_speed:sync", "2") }.to output(/PageSpeed sync/).to_stdout

      expect(Google::PageSpeed::SyncService).to have_received(:call).with(hash_including(limit: 2))
    end
  end
end
