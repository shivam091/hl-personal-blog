# encoding: UTF-8

require "rails_helper"

RSpec.describe DashboardHelper, type: :helper do
  it "groups referrers by host as the frontend stores them, dots swapped for underscores" do
    referrers = {
      "google_com" => 1,
      "www_google_co_in" => 1,
      "www_mojeek_com" => 1,
      "x_com" => 2,
      "t_co" => 3,
      "news_ycombinator_com" => 4,
      "l_facebook_com" => 5,
      "direct" => 6,
      "internal" => 7,
      "microsoft_com" => 8
    }

    expect(helper.referrer_groups(referrers)).to eq("Search" => 3, "Social" => 14, "Direct" => 6, "Internal" => 7, "Other sites" => 8)
  end

  it "keeps a search engine's mail and assistant hosts, and its other sites, out of Search" do
    referrers = {
      "mail_google_com" => 1,
      "outlook_live_com" => 1,
      "gemini_google_com" => 2,
      "chatgpt_com" => 2,
      "asistent_seznam_cz" => 2,
      "search_yahoo_com" => 4,
      "search_seznam_cz" => 4,
      "com_google_android_googlequicksearchbox" => 4,
      "app_daily_dev" => 8,
      "fosstodon_org" => 8,
      "docs_google_com" => 16
    }

    expect(helper.referrer_groups(referrers)).to eq("Email" => 2, "AI" => 6, "Search" => 12, "Social" => 16, "Other sites" => 16)
  end

  it "shows stored referrer keys as hosts" do
    expect(helper.referrer_hosts("google_com" => 2, "google.com" => 1, "direct" => 3)).to eq("google.com" => 3, "direct" => 3)
  end
end
