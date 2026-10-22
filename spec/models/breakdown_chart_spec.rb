# encoding: UTF-8

require "rails_helper"

RSpec.describe BreakdownChart do
  let(:period) { Period.new(
    {from: "2026-09-01", to: "2026-10-31"},
    today: Date.new(2026, 11, 1)
  ) }

  def read(**params)
    described_class::Plotting.read(params, width: 2, period: period)
  end

  it "keeps the ticked rows, once each and no more than the chart can tell apart" do
    rows = Array.new(described_class::ROWS + 1) do |index|
      ["row #{index}", nil]
    end

    plotting = read(plot: [*rows, rows.first].to_json)

    expect(plotting.rows).to eq(rows.first(described_class::ROWS))
    expect(plotting.query[:plot]).to eq(rows.first(described_class::ROWS).to_json)
  end

  it "falls back to the leading rows on a hand-edited plot that doesn't fit the breakdown" do
    expect(read(plot: "[[").rows).to be_nil
    expect(read(plot: [["one"]].to_json).rows).to be_nil
    expect(read(plot: [[1, "two"]].to_json).rows).to be_nil
  end

  it "keeps defaults out of the URL" do
    plotting = read

    expect([plotting.rows, plotting.total, plotting.by]).to eq([nil, true, "week"])
    expect(plotting.query).to eq({})
    expect(read(plot_total: "0", plot_by: "day").query).to eq(plot_total: "0", plot_by: "day")
  end

  it "knows which rows it charts" do
    chart = described_class.new(rows: [described_class::Row.new(values: ["a", nil])])

    expect(chart.plotted?(["a", nil])).to be(true)
    expect(chart.plotted?(["a", "b"])).to be(false)
  end
end
