# encoding: UTF-8

require "rails_helper"

RSpec.describe "Icons", type: :request do
  let(:sprite) {
    Nokogiri::XML(Rails.root.join("app/assets/images/icons.svg").read)
  }
  let(:symbols) { sprite.css("symbol").map { |symbol| symbol["id"] } }

  it "is a valid sprite with unique symbols" do
    expect(sprite.errors).to be_empty
    expect(symbols).to eq(symbols.uniq)
  end

  # A missing symbol renders as blank space, with no error anywhere.
  it "only uses icons the sprite has" do
    get feed_entries_path

    used = Nokogiri::HTML5(response.body).css("svg use").map do |use|
      use["href"].split("#").last
    end
    expect(used).not_to be_empty
    expect(used.uniq - symbols).to be_empty
  end
end
