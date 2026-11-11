# encoding: UTF-8

require "rails_helper"

RSpec.describe GenerativeAiHelper, type: :helper do
  it "names a page Google lists by URL by its path, and the home page by a slash" do
    expect(helper.generative_ai_page("https://blog.example.com/post/a")).to eq("/post/a")
    expect(helper.generative_ai_page("HTTPS://blog.example.com")).to eq("/")
  end

  it "dashes a share of nothing rather than showing 0%" do
    expect(helper.generative_ai_share(1, 8)).to eq("12.5%")
    expect(helper.generative_ai_share(1, 0)).to include("—")
  end

  it "has no rate without both figures" do
    expect(helper.generative_ai_rate(1, 4)).to eq(0.25)
    expect(helper.generative_ai_rate(nil, 4)).to be_nil
    expect(helper.generative_ai_rate(1, 0)).to be_nil
  end
end
