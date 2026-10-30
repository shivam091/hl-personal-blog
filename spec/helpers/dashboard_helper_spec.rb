# encoding: UTF-8

require "rails_helper"

RSpec.describe DashboardHelper, type: :helper do
  it "shows stored referrer keys as hosts" do
    expect(helper.referrer_hosts("google_com" => 2, "google.com" => 1, "direct" => 3)).to eq("google.com" => 3, "direct" => 3)
  end
end
