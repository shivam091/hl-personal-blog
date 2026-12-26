# encoding: UTF-8

require "rails_helper"

RSpec.describe DashboardLayout do
  let(:layout) { described_class.current }
  let(:keys) { layout.items.map(&:key) }

  it "follows the file until customized, and stores nothing for the file's own choices" do
    expect(layout).not_to be_customized
    expect([layout.granularity, layout.default_period]).to eq(["automatic", 28])

    layout.save(shown: keys, granularity: "automatic", period: "28")
    expect(ScreenSetting.count).to eq(0)
  end

  it "keeps the cards' order and hidden ones, and what the dashboard opens on" do
    layout.save(
      shown: %w[search tiles],
      hidden: keys - %w[search tiles],
      granularity: "week",
      period: "7",
      compare: "week",
      exclude: "weekends"
    )
    saved = described_class.current

    expect(saved.visible_keys).to eq(%w[search tiles])
    expect([saved.shows?(:search, :bing), saved.shows?(:bing)]).to eq([true, false])
    expect(saved.granularity).to eq("week")
    expect(saved.period_defaults).to eq(default_preset: 7, default_compare: "week", default_exclude: "weekends")
  end

  it "ignores cards and choices it doesn't know" do
    layout.save(shown: [*keys, "gone"], granularity: "hour", period: "9")

    expect(ScreenSetting.count).to eq(0)
  end

  it "has a place in the view for every card it defines" do
    source = Rails.root.join("app/views/dashboard/show.html.haml").read

    expect(source.scan(/- when "(\w+)"/).flatten).to match_array(keys)
  end

  it "isn't taken for a list, which could be sorted or have saved searches" do
    expect(ListLayout.keys).not_to include("dashboard")
    expect(SavedSearch.lists).not_to have_key("dashboard")
    expect(ScreenLayout.keys).to eq(["dashboard", *ListLayout.keys])
  end
end
