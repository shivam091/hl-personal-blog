# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::AnnotationService do
  let(:today) { Date.new(2026, 11, 30) }
  let(:posted) { [] }

  def entry(name, published_at)
    FeedEntry.create!(
      name: name,
      url: "https://harshal-ladhe.in/post/#{name.parameterize}",
      type: "post",
      published_at: published_at,
      last_modified_at: published_at
    )
  end

  def stub_list(results)
    mixpanel_stubs.get("/api/app/projects/123/annotations") do
      [200, {}, {results: results}.to_json]
    end
    mixpanel_stubs.post("/api/app/projects/123/annotations") do |env|
      posted << JSON.parse(env.body)
      [200, {}, {results: {id: 1}}.to_json]
    end
  end

  it "marks each recent post once, leaving those already marked" do
    entry("Grid layouts", Time.zone.parse("2026-11-20 09:30"))
    entry("Flexbox gaps", Time.zone.parse("2026-11-25 18:00"))
    entry("Too old", Time.zone.parse("2026-10-01 09:00"))
    stub_list([
      {
        "date" => "2026-11-20 09:30:00",
        "description" => "Published: Grid layouts"
      }
    ])

    result = described_class.call(client: mixpanel_client, today: today)

    expect([result.created, result.unchanged, result.errors]).to eq([1, 1, []])
    expect(posted).to eq([
      {
        "date" => "2026-11-25 18:00:00",
        "description" => "Published: Flexbox gaps"
      }
    ])
  end

  it "reports a refusal instead of raising" do
    entry("Grid layouts", Time.zone.parse("2026-11-20 09:30"))
    mixpanel_stubs.get("/api/app/projects/123/annotations") do
      [403, {}, {error: "forbidden"}.to_json]
    end

    result = described_class.call(client: mixpanel_client, today: today)

    expect(result.created).to eq(0)
    expect(result.errors.first).to start_with("Mixpanel annotations:")
  end

  it "says so when Mixpanel isn't configured" do
    result = described_class.call(client: Mixpanel::Client.new(
      project_id: nil,
      username: nil,
      secret: nil
    ), today: today)

    expect(result.errors).to eq([Mixpanel::Client::NOT_CONFIGURED])
  end
end
