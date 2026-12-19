# encoding: UTF-8

require "rails_helper"

RSpec.describe ViewComparison do
  let(:today) { Date.new(2026, 10, 12) }
  let(:period) { Period.new(
    {from: "2026-10-06", to: "2026-10-12"},
    today: today
  ) }

  def blog(path, views)
    PageView.collection.insert_one("_id" => path, "slug" => path, "countriesByDay" => {"2026-10-09" => {"IN" => views}})
  end

  def tracked(path, views)
    Array.new(views) { mixpanel_view(Date.new(2026, 10, 9), path) }
  end

  before do
    blog("/post/a", 100)
    blog("/post/b", 40)
    blog("/post/blog-only", 40)
    blog("/post/c", 3)
    store_mixpanel(Date.new(2026, 10, 9) => tracked("/post/a", 80) + tracked("/post/mixpanel-only", 50) + tracked("/post/b", 40) + tracked("/post/c", 1))
  end

  subject(:comparison) { described_class.new(
    BlogStats.new(period),
    Mixpanel::Summary.new(period)
  ) }

  it "lists every page either side counted, busiest first, then by path" do
    expect(comparison.rows.map(&:first)).to eq([
      "/post/a", "/post/mixpanel-only", "/post/b", "/post/blog-only", "/post/c"
    ])
  end

  it "gives Mixpanel's difference as a share of the blog's count, leaving it blank when the blog saw nothing" do
    differences = comparison.rows.to_h do |path, *, difference|
      [path, difference]
    end

    expect(differences).to include(
      "/post/a" => be_within(0.0001).of(-0.2),
      "/post/b" => 0.0,
      "/post/blog-only" => -1.0,
      "/post/mixpanel-only" => nil
    )
  end

  it "counts the blog's views only on the days Mixpanel has synced" do
    PageView.collection.update_one({"_id" => "/post/a"}, {"$set" => {"countriesByDay.2026-10-11" => {"IN" => 500}}})

    expect(comparison.rows.to_h { |path, views, *| [path, views] }["/post/a"]).to eq(100)
    expect(comparison.share).to be_within(0.0001).of(171 / 183.0)
  end

  it "exports the rows with the difference rounded" do
    rows = CSV.parse(comparison.to_csv)

    expect(rows.first).to eq(described_class::CSV_HEADERS)
    expect(rows.find { |row| row.first == "/post/c" }).to eq(["/post/c", "3", "1", "-0.6667"])
    expect(rows.find { |row| row.first == "/post/mixpanel-only" }).to eq(["/post/mixpanel-only", "0", "50", nil])
  end
end
