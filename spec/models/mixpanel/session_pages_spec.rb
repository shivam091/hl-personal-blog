# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::SessionPages, type: :model do
  def event(name, minute, **props)
    Mixpanel::Event.new(
      name: name,
      time: Time.zone.parse("2026-12-26 10:00") + minute.minutes,
      path: "/post/a",
      props: props.transform_keys(&:to_s)
    )
  end

  it "keeps the furthest step a view reached, and only for the drill-down" do
    pages = described_class.new([
      event("page_viewed", 0),
      event("page_leave", 1, engagement_step: "action"),
      event("page_leave", 2, engagement_step: "scroll"),
      event("page_leave", 3)
    ])

    expect(pages.map { |page, _| page["engagement_step"] }).to eq(["action"])
    expect(pages.rows.first).not_to have_key("engagement_step")
  end

  it "leaves out a step the blog doesn't have" do
    pages = described_class.new([event("page_viewed", 0), event("page_leave", 1, engagement_step: "juggled")])

    expect(pages.map { |page, _| page["engagement_step"] }).to eq([nil])
  end
end
