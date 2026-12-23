# encoding: UTF-8

require "rails_helper"

RSpec.describe Reports::HealthHelper, type: :helper do
  it "dots each line's earlier period in the line's colour, or the chart's default for it" do
    lines = [
      ChartsHelper::Series.new(name: "Median", values: [1, 2]),
      ChartsHelper::Series.new(name: "Memory", values: [3, 4], color: "#123456")
    ]

    earlier = helper.with_earlier_lines(lines, [[5], [6, 7, 8]], 2, "November")

    expect(earlier.drop(2).map do |line|
      [line.name, line.values, line.color, line.dotted, line.against]
    end)
      .to eq([["Median, November", [5, nil], ChartsHelper::LINE_COLORS[0], true, lines[0]], ["Memory, November", [6, 7], "#123456", true, lines[1]]])
  end

  it "leaves the lines alone with nothing to compare" do
    lines = [ChartsHelper::Series.new(name: "Median", values: [1])]

    expect(helper.with_earlier_lines(lines, nil, 1, "November")).to eq(lines)
  end
end
