# encoding: UTF-8

require "rails_helper"

RSpec.describe Brave::PageStatus do
  def page(path, modified: 1, **attributes)
    SitemapPage.create!(url: "https://harshal-ladhe.in/#{path}", last_modified_at: Time.utc(2026, 12, modified), **attributes)
  end

  def status(page, **fields)
    described_class.create!(sitemap_page: page, **fields)
  end

  it "has a page due until it's in Brave or submitted, and again once it changes or goes" do
    gone = Time.utc(2026, 12, 20)
    unchecked = page("unchecked")
    missing = page("missing").tap { |it| status(it, found: false) }
    page("found").tap { |it| status(it, found: true) }
    page("submitted").tap { |it| status(it, found: false, submitted_at: Time.utc(2026, 12, 5)) }
    changed = page("changed", modified: 10).tap { |it| status(it, submitted_at: Time.utc(2026, 12, 5)) }
    removed = page("removed", removed_from_sitemap_at: gone).tap { |it| status(it, found: true) }
    page("removal-sent", removed_from_sitemap_at: gone).tap { |it| status(it, submitted_at: Time.utc(2026, 12, 21)) }
    page("never-there", removed_from_sitemap_at: gone)

    expect(described_class.page_ids_in(described_class::DUE)).to contain_exactly(unchecked.id, missing.id, changed.id, removed.id)
  end

  it "puts the most read due pages first" do
    page("post/quiet")
    page("post/read")
    PageView.collection.insert_one(_id: "/post/read", visitorCount: 40)

    expect(described_class.due_pages(1).map { |page, views| [page.url, views] }).to eq([["https://harshal-ladhe.in/post/read", 40]])
  end

  it "marks a page submitted without losing what the sync found" do
    found = page("a").tap { |it| status(it, found: false, checked_at: Time.utc(2026, 12, 2)) }

    described_class.mark_submitted([found, page("b")])

    expect(described_class.count).to eq(2)
    expect(described_class.find_by(sitemap_page_id: found.id)).to have_attributes(found: false, submitted_at: be_present)
  end
end
