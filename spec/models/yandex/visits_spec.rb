# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::Visits do
  let(:visits) {
    described_class.new(Period.new({from: "2026-12-01", to: "2026-12-02"}))
  }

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

  it "knows visits from Yandex search by the referring site, whatever its country, and leaves its other sites out" do
    Mixpanel::Event.create!(
      _id: "e1",
      name: "page_viewed",
      date: Date.new(2026, 12, 1),
      session_id: "a"
    )
    %w[yandex.ru www.yandex.com yandex.com.tr ya.ru].each_with_index do |domain, index|
      session("search-#{index}", domain)
    end
    %w[mail.yandex.ru webmaster.yandex.com notyandex.ru www.google.com].each_with_index do |domain, index|
      session("other-#{index}", domain)
    end
    session("bot", "yandex.ru", bot: true)

    expect(visits.total).to eq(4)
    expect(visits.daily).to eq([4, nil])
    expect(visits.by_page).to eq("/post/a" => 4)
  end
end
