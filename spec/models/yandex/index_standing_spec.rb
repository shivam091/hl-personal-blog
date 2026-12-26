# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::IndexStanding do
  let(:standing) { described_class.new }

  def status(path, **attributes)
    page = SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: Time.current
    )
    Yandex::UrlStatus.create!(sitemap_page: page, url: page.url, **attributes)
  end

  it "has nothing to show before a sync" do
    expect(standing).not_to be_any
  end

  it "counts the pages in search and why the others are out, most common first" do
    status("/a", state: "in_search")
    status("/b", state: "excluded", excluded_reason: "DUPLICATE")
    status("/c", state: "excluded", excluded_reason: "LOW_QUALITY")
    status("/d", state: "excluded", excluded_reason: "LOW_QUALITY")
    status("/e", state: "excluded")

    expect([standing.in_search, standing.checked]).to eq([1, 5])
    expect(standing.exclusions).to eq([["LOW_QUALITY", 2], [nil, 1], ["DUPLICATE", 1]])
  end

  it "leaves out pages gone from the sitemap" do
    status("/a", state: "in_search")
    status("/gone", state: "excluded", excluded_reason: "DUPLICATE")
    SitemapPage.find_by(url: "https://blog.example.com/gone").update!(removed_from_sitemap_at: Time.current)

    expect(standing.checked).to eq(1)
    expect(standing.exclusions).to be_empty
  end

  it "takes each figure from the last day that has it, and only the problems found" do
    Yandex::HealthDay.create!(
      date: Date.current - 1,
      quality_index: 30,
      in_search: 10
    )
    Yandex::HealthDay.create!(date: Date.current, in_search: 12)
    Yandex::SiteProblem.create!(
      code: "NO_REGIONS",
      severity: "RECOMMENDATION",
      state: "PRESENT"
    )
    Yandex::SiteProblem.create!(
      code: "SOFT_404",
      severity: "FATAL",
      state: "ABSENT"
    )

    expect([standing.latest(:quality_index).quality_index, standing.latest(:in_search).in_search]).to eq([30, 12])
    expect(standing.problems.map(&:code)).to eq(["NO_REGIONS"])
  end
end
