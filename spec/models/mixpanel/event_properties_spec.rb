# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::EventProperties do
  def event(props = {}, **fields)
    Mixpanel::Event.new(name: "share", props: props.stringify_keys, **fields)
  end

  it "puts the event's own properties before its visit's, fewest values first" do
    properties = described_class.new([
      event({title: "a", method: "x"}, path: "/a"),
      event(
        {
          title: "b",
          method: "x"
        },
        path: "/b"
      ),
      event({title: "c", method: "y"}, path: "/b")
    ])

    expect(properties.varying.map(&:key)).to eq(%w[method title path])
  end

  it "leaves click ids out, on their own and in a query string" do
    properties = described_class.new([event({fbclid: "1", search: "?fbclid=1"}), event({
      fbclid: "2",
      search: "?fbclid=2&utm_source=mail"
    }), event({search: "?utm_source=mail"})])

    expect(properties.varying.map(&:key)).to eq(%w[search])
    expect(properties.find("search").counts).to eq([["?utm_source=mail", 2], ["(none)", 1]])
  end

  it "keeps what every event shares apart, without what none carries" do
    properties = described_class.new([event({whole: false}, path: "/a"), event({whole: false}, path: "/a")])

    expect(properties.varying).to be_empty
    expect(properties.constant).to eq("whole" => "false", "path" => "/a")
  end

  it "takes a visit's details from the session when the event lacks them" do
    Mixpanel::Session.create!(
      _id: "s-1",
      browser: "Safari",
      source: "google",
      pages: [{"path" => "/a", "content_group" => "post"}]
    )

    expect(described_class.new([event({}, session_id: "s-1", path: "/a")]).constant)
      .to include("browser" => "Safari", "initial_source" => "google", "content_group" => "post")
  end

  it "reads only a figure of many values as numbers" do
    few = described_class.new((1..10).map { |value| event({seconds: value}) }).find("seconds")
    many = described_class.new([*(1..11).map { |value| event({seconds: value}) }, event]).find("seconds")
    mixed = described_class.new((1..11).map do |value|
      event({seconds: value.odd? ? value : value.to_s})
    end).find("seconds")

    expect([few, many, mixed].map(&:numeric?)).to eq([false, true, false])
    expect(many).to have_attributes(missing: 1)
    expect(many.spread(0.5)).to eq(6)
  end
end
