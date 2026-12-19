# encoding: UTF-8

require "rails_helper"

RSpec.describe ChartFigure do
  def figure(value = nil)
    described_class.new({search_figure: value}, param: :search_figure)
  end

  it "opens on clicks, and keeps only another choice in the URL" do
    expect([figure.field, figure.query]).to eq([:clicks, {}])
    expect([figure("impressions").field, figure("impressions").label]).to eq([:impressions, "Impressions"])
    expect(figure("impressions").query).to eq({search_figure: "impressions"})
    expect(figure("position").field).to eq(:clicks)
  end

  it "switches each card on its own" do
    figures = described_class.for_cards({bing_figure: "impressions"}, %i[search bing])

    expect(figures.transform_values(&:field)).to eq(search: :clicks, bing: :impressions)
  end
end
