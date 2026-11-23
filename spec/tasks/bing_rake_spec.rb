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

  it "seeds the URL inspection history from the pages' current answers" do
    page = CrawledPage.create!(url: "https://example.com/post/seeded", last_modified_at: Time.utc(2026, 12, 1))
    Bing::UrlInfo.create!(crawled_page: page, url: page.url, http_status: 200, fetched_at: 2.days.ago)
    Bing::UrlInfoSnapshot.delete_all

    expect { run("bing:seed_url_info_history") }.to output(/1 page kept as of their last check/).to_stdout

    expect(Bing::UrlInfoSnapshot.history(page.id).sole).to have_attributes(state: "crawled", date: 2.days.ago.to_date)
  end
end
