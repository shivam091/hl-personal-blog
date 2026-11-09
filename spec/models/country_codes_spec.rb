# encoding: UTF-8

require "rails_helper"

RSpec.describe CountryCodes do
  it "matches Search Console's alpha-3 codes, in any case, to alpha-2" do
    expect(described_class.from_iso3("ind")).to eq("IN")
    expect(described_class.from_iso3("NOR")).to eq("NO")
    expect(described_class.from_iso3("XXX")).to be_nil
  end

  it "matches the names Google gives countries to alpha-2" do
    expect(described_class.from_name(" India ")).to eq("IN")
    expect(described_class.from_name("Ivory Coast")).to eq("CI")
    expect(described_class.from_name("Côte d'Ivoire")).to eq("CI")
    expect(described_class.from_name("Atlantis")).to be_nil
  end

  it "upcases a country's code and counts anything else as Unknown" do
    expect(described_class.normalise("in")).to eq("IN")
    expect([nil, "", "UNKNOWN", "XX", "T1", "ZZ"].map do |code|
      described_class.normalise(code)
    end.uniq).to eq(["ZZ"])
    expect(described_class.tally("UNKNOWN" => 2, "T1" => 1, "IN" => 3)).to eq("ZZ" => 3, "IN" => 3)
  end
end
