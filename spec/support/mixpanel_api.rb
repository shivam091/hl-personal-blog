# encoding: UTF-8

module MixpanelApiHelpers
  def mixpanel_stubs
    @mixpanel_stubs ||= Faraday::Adapter::Test::Stubs.new
  end

  def mixpanel_waits
    @mixpanel_waits ||= []
  end

  def mixpanel_client(**options)
    connection = Faraday.new(url: "https://data.mixpanel.com") do |faraday|
      faraday.response :raise_error
      faraday.adapter :test, mixpanel_stubs
    end
    Mixpanel::Client.new(
      project_id: "123",
      username: "sync",
      secret: "secret",
      connection: connection,
      app_connection: connection,
      sleeper: ->(seconds) { mixpanel_waits << seconds },
      **options
    )
  end

  # As the raw export sends it: one JSON object a line.
  def mixpanel_export(*events)
    events.map(&:to_json).join("\n")
  end

  def mixpanel_event(name, time: Time.zone.parse("2026-11-30 10:00"), insert_id: SecureRandom.hex(8), **properties)
    {
      event: name,
      properties: {
        "time" => time.to_i,
        "distinct_id" => "$device:dev-1",
        "$device_id" => "dev-1",
        "$insert_id" => insert_id,
        "$current_url" => "https://harshal-ladhe.in#{properties[:path] || "/post/css/grid"}",
        "session_id" => "s-1",
        "mp_country_code" => "IN",
        "$browser" => "Chrome",
        "$os" => "Linux",
        "$screen_width" => 1920,
        "$screen_height" => 1080,
        "theme" => "dark",
        "consent_status" => "default",
        "initial_source" => "search"
      }.merge(properties.transform_keys(&:to_s))
    }
  end
end

RSpec.configure { |config| config.include MixpanelApiHelpers }
