# encoding: UTF-8

require "rails_helper"

RSpec.describe Filtering::MultiSelect do
  subject(:field) { described_class.new(
    :country,
    field: :country,
    label: "Country",
    choices: {"IN" => "India", "US" => "United States"}
  ) }

  it "reads one value or several, dropping any the list doesn't offer" do
    expect(field.read(country: "IN")).to eq(country: ["IN"])
    expect(field.read(country: %w[US IN XX])).to eq(country: %w[US IN])
    expect(field.read(country: %w[XX])).to eq(country: nil)
    expect(field.read({})).to eq(country: nil)
  end

  it "gives a chip a value, so each can be removed on its own" do
    expect(field.chips(country: %w[IN US])).to eq([["Country: India", :country, "IN"], ["Country: United States", :country, "US"]])
  end

  it "narrows a scope to any of the values" do
    scope = ListSpecDocument.all
    expect(field.apply(scope, country: %w[IN US]).selector).to eq("country" => {"$in" => %w[IN US]})
    expect(field.apply(scope, country: nil)).to equal(scope)
  end
end
