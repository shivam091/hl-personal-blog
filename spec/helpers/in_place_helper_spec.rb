# encoding: UTF-8

require "rails_helper"

RSpec.describe InPlaceHelper, type: :helper do
  def buckets(days, params = {})
    to = Date.new(2026, 12, 27)
    span = Period.new({from: (to - (days - 1)).iso8601, to: to.iso8601})
    granularity = ChartGranularity.new(params, period: span, param: :search_by, default: "week")
    markup = helper.in_place_buckets(granularity, period: span) { |bucket| helper.tag.p("by #{bucket.by}") }
    Nokogiri::HTML5.fragment(markup)
  end

  def sent(page)
    JSON.parse(page.at_css("script[data-in-place=search_by]").text)
  end

  describe "#in_place_buckets" do
    it "shows the bucket picked and sends every other with it" do
      page = buckets(90, search_by: "month")

      expect(page.at_css("div").text).to eq("by month")
      expect(sent(page)).to eq("day" => "<p>by day</p>", "week" => "<p>by week</p>", "month" => "<p>by month</p>")
      expect(page.at_css("script")["data-usual"]).to eq("week")
    end

    it "leaves out a choice with too many buckets, even when it's the one shown" do
      page = buckets(365, search_by: "day")

      expect(page.at_css("div").text).to eq("by day")
      expect(sent(page).keys).to eq(%w[week month])
    end

    it "sends nothing when there's nothing to choose between" do
      expect(buckets(7).css("script")).to be_empty
    end
  end

  describe "#in_place" do
    it "sends the choices beside the one picked, keeping one that isn't sent on show" do
      page = Nokogiri::HTML5.fragment(helper.in_place(:kind, ["", "post"], picked: "rare", usual: "") { |kind| "kind #{kind}" })

      expect(page.at_css("div").text).to eq("kind rare")
      expect(JSON.parse(page.at_css("script").text)).to eq("" => "kind ", "post" => "kind post")
    end

    it "gives the same chart an id of its own in each part" do
      ids = %w[clicks visits].map do |part|
        markup = helper.in_place(:kind, [], picked: "post", usual: "", part: part) { helper.time_chart([["Mon", 1]], y_title: "Views", label: "Views") }
        Nokogiri::HTML5.fragment(markup).at_css("g[id]")["id"]
      end

      expect(ids.uniq.size).to eq(2)
    end
  end

  describe "#in_place_choices" do
    it "keeps the markup sent from ending its script" do
      drawn = {"day" => "<!-- </script><script>alert(1)</script> \u2028 & \"".html_safe}
      page = Nokogiri::HTML5.fragment(helper.in_place_choices(:search_by, "day", drawn))

      expect(page.css("script").size).to eq(1)
      expect(JSON.parse(page.at_css("script").text)).to eq(drawn)
    end
  end
end
