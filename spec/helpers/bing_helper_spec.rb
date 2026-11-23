# encoding: UTF-8

require "rails_helper"

RSpec.describe BingHelper, type: :helper do
  def snapshot(**fields)
    Bing::UrlInfoSnapshot.new(state: "crawled", **fields)
  end

  it "names only what moved since the check before" do
    before = snapshot(state: "not_crawled")
    crawled = snapshot(http_status: 200, last_crawled_at: Time.utc(2026, 12, 10))
    again = snapshot(http_status: 200, last_crawled_at: Time.utc(2026, 12, 15))
    refused = snapshot(http_status: 200, last_crawled_at: Time.utc(2026, 12, 15), error: "InvalidApiKey (HTTP 400)")

    expect(helper.url_info_changes(before, nil)).to eq(["First check"])
    expect(helper.url_info_changes(crawled, before)).to eq(["Not crawled → Crawled"])
    expect(helper.url_info_changes(again, crawled)).to eq(["Crawled again"])
    expect(helper.url_info_changes(refused, again)).to eq(["Refused"])
    expect(helper.url_info_changes(again, refused)).to eq(["Answered again"])
    expect(helper.url_info_changes(again, again)).to eq([])
  end

  it "leaves a state no page was in off the chart" do
    series = helper.url_info_state_series("crawled" => [1, 2], "failed" => [0, 0], "not_crawled" => [1, 0])

    expect(series.map(&:name)).to eq(["Crawled", "Not crawled"])
    expect(series.first.color).to eq(BingHelper::URL_INFO_COLORS["crawled"])
  end
end
