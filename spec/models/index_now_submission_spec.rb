# encoding: UTF-8

require "rails_helper"

RSpec.describe IndexNowSubmission do
  def errors(**attributes)
    described_class.new(**attributes).tap(&:validate).errors.to_hash
  end

  it "needs a past day only when sending pages changed since one" do
    expect(errors(pages: "waiting")).to be_empty
    expect(errors(pages: "since")).to eq(since: ["can't be blank"])
    expect(errors(pages: "since", since: "soon")).to eq(since: ["is not a valid date"])
    expect(errors(pages: "since", since: Date.tomorrow.iso8601)).to eq(since: ["can't be in the future"])
    expect(errors(pages: "sometimes")).to include(:pages)
  end

  it "picks pages changed or removed on or after the day, in IST, and only sitemap pages for every page" do
    early = SitemapPage.create!(
      url: "https://blog.example.com/early",
      last_modified_at: Time.zone.parse("2026-11-30 23:59")
    )
    late = SitemapPage.create!(
      url: "https://blog.example.com/late",
      last_modified_at: Time.zone.parse("2026-12-01 00:00")
    )
    Bing::IndexNowPage.create!(
      sitemap_page: late,
      submitted_at: Time.zone.parse("2026-12-02 00:00")
    )

    removed = SitemapPage.create!(
      url: "https://blog.example.com/removed",
      last_modified_at: Time.zone.parse("2026-11-01 00:00"),
      removed_from_sitemap_at: Time.zone.parse("2026-12-01 00:00")
    )
    Bing::IndexNowPage.create!(
      sitemap_page: removed,
      submitted_at: Time.zone.parse("2026-11-02 00:00")
    )

    expect(described_class.new(pages: "since", since: "2026-12-01").scope.to_a).to contain_exactly(late, removed)
    expect(described_class.new(pages: "every").scope.to_a).to contain_exactly(early, late)
    expect(described_class.new.scope.to_a).to contain_exactly(early, removed)
  end
end
