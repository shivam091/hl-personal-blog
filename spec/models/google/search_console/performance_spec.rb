# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::Performance do
  it "keeps search types to the ones Search Console reports" do
    expect(Google::SearchConsole::DeviceStat.new(
      date: Date.current,
      page: "https://example.com/",
      device: "mobile",
      search_type: "maps"
    )).not_to be_valid
  end

  it "keys rows by search type too, so the same page and day can hold each type's figures" do
    attributes = {
      date: Date.current,
      page: "https://example.com/",
      device: "mobile"
    }
    Google::SearchConsole::DeviceStat.sync([attributes.merge(search_type: "web", clicks: 1), attributes.merge(search_type: "image", clicks: 2)])

    expect(Google::SearchConsole::DeviceStat.pluck(:search_type, :clicks)).to contain_exactly(["web", 1], ["image", 2])
  end

  it "averages positions over the rows that have one, as Discover's are stored as zero" do
    Google::SearchConsole::DeviceStat.create!(
      date: Date.current,
      page: "https://example.com/",
      device: "mobile",
      search_type: "web",
      impressions: 10,
      position: 4.0
    )
    Google::SearchConsole::DeviceStat.create!(
      date: Date.current,
      page: "https://example.com/",
      device: "mobile",
      search_type: "discover",
      impressions: 90,
      position: 0.0
    )

    expect(Google::SearchConsole::DeviceStat.grouped(Google::SearchConsole::DeviceStat.all, by: [:device]).first.position).to eq(4.0)
  end
end
