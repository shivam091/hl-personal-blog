# encoding: UTF-8

require "rails_helper"

RSpec.describe Filtering::Country do
  subject(:field) { described_class.new(
    :country,
    field: :country,
    label: "Country",
    choices: {"IN" => "India", "US" => "United States"}
  ) }

  let(:except_india) { CountryCodes::Except.new("IN") }

  it "reads a country picked or one left out, in any case, dropping any the list doesn't offer" do
    expect(field.read(country: "in")).to eq(country: "IN", ex_country: nil)
    expect(field.read(ex_country: "in")).to eq(country: nil, ex_country: "IN")
    expect(field.read(ex_country: "XX")).to eq(country: nil, ex_country: nil)
  end

  it "leaves none out while one is picked" do
    expect(field.read(country: "US", ex_country: "IN")).to eq(country: "US", ex_country: nil)
  end

  it "narrows a scope to the country, or to every other one" do
    scope = ListSpecDocument.all
    expect(field.apply(scope, country: "IN").selector).to eq("country" => "IN")
    expect(field.apply(scope, ex_country: "IN").selector).to eq("country" => {"$ne" => "IN"})
    expect(field.apply(scope, {})).to equal(scope)
  end

  it "keeps what's left out in the filter's links, with a chip to put it back" do
    filtering = Filtering.new({ex_country: "IN"}, fields: [field])

    expect(filtering.country).to eq(except_india)
    expect(filtering.query).to eq(ex_country: "IN")
    expect(filtering.chips).to eq([["Country: not India", :ex_country]])
  end

  it "leaves one out of a filter that picks several too" do
    several = Filtering::Countries.new(
      :country,
      field: :country,
      label: "Countries",
      choices: %w[IN US]
    )

    expect(several.read(country: %w[in us])).to eq(country: %w[IN US], ex_country: nil)
    expect(several.country(several.read(ex_country: "IN"))).to eq(except_india)
  end
end
