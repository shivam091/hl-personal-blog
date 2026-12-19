# encoding: UTF-8

require "rails_helper"

RSpec.describe Seznam::Visits do
  let(:period) { Period.new({from: "2026-12-01", to: "2026-12-02"}) }

  def session(id, domain, **attributes)
    Mixpanel::Session.create!(
      _id: id,
      device_id: id,
      date: Date.new(2026, 12, 1),
      referring_domain: domain,
      landing_path: "/post/a",
      **attributes
    )
  end

  it "keeps visits from Seznam search, its assistant and its other sites apart" do
    Mixpanel::Event.create!(
      _id: "e1",
      name: "page_viewed",
      date: Date.new(2026, 12, 1),
      session_id: "a"
    )
    %w[search.seznam.cz www.search.seznam.cz].each_with_index do |domain, index|
      session("search-#{index}", domain)
    end
    session("assistant", "asistent.seznam.cz")
    %w[email.seznam.cz www.seznamzpravy.cz notsearch.seznam.cz].each_with_index do |domain, index|
      session("other-#{index}", domain)
    end
    session("bot", "search.seznam.cz", bot: true)

    expect(described_class.new(period).daily).to eq([2, nil])
    expect(Seznam::AssistantVisits.new(period).by_page).to eq("/post/a" => 1)
  end
end
