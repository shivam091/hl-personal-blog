# encoding: UTF-8

require "rails_helper"

RSpec.describe BotTraffic do
  let(:period) { Period.new({from: "2026-10-10", to: "2026-10-12"}) }

  before do
    PageView.collection.insert_many([
      {
        "_id" => "/a",
        "slug" => "/a",
        "botsByDay" => {"2026-10-01" => 9, "2026-10-10" => 4, "2026-10-11" => 5},
        "botSourcesByDay" => {
          "2026-10-11" => {
            "Googlebot|US" => 2,
            "Googlebot|DE" => 1,
            "facebookexternalhit|US" => 2
          }
        }
      },
      {
        "_id" => "/b",
        "slug" => "/b",
        "botsByDay" => {"2026-10-12" => 1},
        "botSourcesByDay" => {"2026-10-12" => {"webdriver|UNKNOWN" => 1}}
      },
      {"_id" => "/c", "slug" => "/c", "visitorCount" => 3}
    ])
  end

  it "adds up the period's hits by bot, country and page, busiest first" do
    traffic = described_class.new(period)

    expect(traffic.names).to eq("Googlebot" => 3, "facebookexternalhit" => 2, "webdriver" => 1)
    expect(traffic.countries.to_a).to eq([["US", 4], ["DE", 1], ["ZZ", 1]])
    expect(traffic.pages.to_a).to eq([["/a", 5], ["/b", 1]])
    expect(traffic.names_for("/a", "US")).to eq("Googlebot" => 2, "facebookexternalhit" => 2)
    expect(traffic.names_for("/b", "US")).to be_empty
    expect(traffic.max).to eq(4)
  end

  it "counts the hits from before sources were recorded as unnamed" do
    traffic = described_class.new(period)

    expect(traffic).to have_attributes(hits: 10, unnamed: 4, first_day: Date.new(2026, 10, 11))
  end

  it "narrows to the countries picked without calling the rest unnamed" do
    traffic = described_class.new(period, only: ["DE"])

    expect(traffic.countries).to eq("DE" => 1)
    expect(traffic.names).to eq("Googlebot" => 1)
    expect(traffic.unnamed).to eq(4)
  end

  it "keeps to the pages given" do
    expect(described_class.new(period, page_views: [PageView.find("/b")]).names).to eq("webdriver" => 1)
  end
end
