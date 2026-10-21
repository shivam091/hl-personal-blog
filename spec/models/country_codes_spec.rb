# encoding: UTF-8

require "rails_helper"

RSpec.describe CountryCodes do
  it "upcases a country's code and counts anything else as Unknown" do
    expect(described_class.normalise("in")).to eq("IN")
    expect([nil, "", "UNKNOWN", "XX", "T1", "ZZ"].map { |code| described_class.normalise(code) }.uniq).to eq(["ZZ"])
  end
end
