# encoding: UTF-8

require "rails_helper"

RSpec.describe CountryCodes do
  it "upcases a country's code and counts anything else as Unknown" do
    expect(described_class.normalise("in")).to eq("IN")
    expect([nil, "", "UNKNOWN", "XX", "T1", "ZZ"].map do |code|
      described_class.normalise(code)
    end.uniq).to eq(["ZZ"])
    expect(described_class.tally("UNKNOWN" => 2, "T1" => 1, "IN" => 3)).to eq("ZZ" => 3, "IN" => 3)
  end
end
