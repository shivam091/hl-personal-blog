# encoding: UTF-8

require "rails_helper"

RSpec.describe NumberMemoHelper, type: :helper do
  it "keeps figures apart by kind, type and options" do
    expect(helper.number_with_delimiter(1234)).to eq("1,234")
    expect(helper.number_with_delimiter(1234.0)).to eq("1,234.0")
    expect(helper.number_with_delimiter(1234, delimiter: " ")).to eq("1 234")
    expect(helper.number_to_percentage(1234, precision: 1)).to eq("1234.0%")
    expect(helper.number_to_percentage(1234, precision: 0)).to eq("1234%")
    expect(helper.number_with_delimiter(nil)).to be_nil
  end

  it "isn't changed by a caller adding to its figure" do
    helper.number_with_delimiter(1234) << " views"

    expect(helper.number_with_delimiter(1234)).to eq("1,234")
  end

  it "leaves text that isn't a number to be escaped by the page" do
    2.times { expect(helper.number_with_delimiter("<b>")).not_to be_html_safe }
    expect(helper.number_with_delimiter(5)).to be_html_safe
  end
end
