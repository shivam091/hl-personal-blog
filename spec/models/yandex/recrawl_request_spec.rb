# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::RecrawlRequest do
  def page(path, modified:, crawled: nil, **attributes)
    page = SitemapPage.create!(
      url: "https://blog.example.com/#{path}",
      last_modified_at: Time.utc(2026, 12, modified),
      **attributes
    )
    Yandex::UrlStatus.create!(
      sitemap_page: page,
      url: page.url,
      state: "crawled",
      last_crawled_at: Time.utc(2026, 12, crawled)
    ) if crawled
    page.url
  end

  def asked(url, state, day)
    described_class.create!(
      task_id: "#{url}-#{day}",
      url: url,
      state: state,
      requested_at: Time.utc(2026, 12, day)
    )
  end

  it "counts pages as waiting until Yandex has crawled the change or taken a request for it" do
    page("current", modified: 1, crawled: 5)
    changed = page("changed", modified: 10, crawled: 5)
    never = page("never", modified: 2)
    asked(page("asked", modified: 10, crawled: 5), "IN_PROGRESS", 11)
    failed = page("failed", modified: 9, crawled: 5)
    asked(failed, "FAILED", 11)
    page("gone", modified: 10, removed_from_sitemap_at: Time.utc(2026, 12, 11))

    expect(described_class.waiting_urls).to eq([changed, failed, never])
  end
end
