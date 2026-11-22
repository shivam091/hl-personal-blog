# encoding: UTF-8

require "rails_helper"

RSpec.describe Mixpanel::Client do
  let(:client) { mixpanel_client }
  let(:date) { Date.new(2026, 11, 30) }

  it "opens the project on its region's own host, or not at all without one" do
    expect(described_class.new(project_id: "123", host: "data.mixpanel.com").project_url).to eq("https://mixpanel.com/project/123")
    expect(described_class.new(project_id: "123", host: "data-eu.mixpanel.com").project_url).to eq("https://eu.mixpanel.com/project/123")
    expect(described_class.new(project_id: nil).project_url).to be_nil
  end

  it "reads a day's export a line at a time" do
    mixpanel_stubs.get("/api/2.0/export") { [200, {}, mixpanel_export(mixpanel_event("page_viewed"), mixpanel_event("page_leave"))] }

    expect(client.export(date).map { |event| event["event"] }).to eq(%w[page_viewed page_leave])
  end

  it "tries again after 2, 4, 8 and 16 seconds while Mixpanel is limiting or failing, then gives up" do
    mixpanel_stubs.get("/api/2.0/export") { [429, {}, {error: "rate limit exceeded"}.to_json] }

    expect { client.export(date) }.to raise_error(Mixpanel::Client::Error, "rate limit exceeded") { |error| expect(error.status).to eq(429) }
    expect(mixpanel_waits).to eq([2, 4, 8, 16])
  end

  it "stops waiting once a try gets through" do
    calls = 0
    mixpanel_stubs.get("/api/2.0/export") do
      calls += 1
      calls < 3 ? [503, {}, "busy"] : [200, {}, mixpanel_export(mixpanel_event("page_viewed"))]
    end

    expect(client.export(date).size).to eq(1)
    expect(mixpanel_waits).to eq([2, 4])
  end

  it "tries again when the stream breaks off partway" do
    calls = 0
    mixpanel_stubs.get("/api/2.0/export") do
      calls += 1
      calls == 1 ? [200, {}, "#{mixpanel_export(mixpanel_event("page_viewed"))}\n{\"event\":\"pag"] : [200, {}, mixpanel_export(mixpanel_event("page_viewed"))]
    end

    expect(client.export(date).size).to eq(1)
    expect(mixpanel_waits).to eq([2])
  end

  it "doesn't try again when the login is refused" do
    mixpanel_stubs.get("/api/2.0/export") { [401, {}, {error: "Invalid credentials"}.to_json] }

    expect { client.export(date) }.to raise_error(Mixpanel::Client::Error, "Invalid credentials")
    expect(mixpanel_waits).to be_empty
  end

  it "says which setting to fix when the export is asked of the wrong region" do
    mixpanel_stubs.get("/api/2.0/export") { [200, {}, "terminated early"] }

    expect { client.export(date) }.to raise_error(Mixpanel::Client::Error, /data_host/)
    expect(mixpanel_waits).to be_empty
  end

  it "links a replay in the project's region" do
    expect(mixpanel_client(host: "data-eu.mixpanel.com").replay_url("r 1", distinct_id: "d", time: 5))
      .to eq("https://eu.mixpanel.com/project/123/app/session-replay#replay_id=r%201&distinct_id=d&time=5")
  end
end
