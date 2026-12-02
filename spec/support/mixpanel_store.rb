# encoding: UTF-8

module MixpanelStoreHelpers
  # Synced a day at a time, as the export dates every event by the day asked
  # for rather than by its own time.
  def store_mixpanel(events_by_date)
    events_by_date.each do |date, events|
      stubs = Faraday::Adapter::Test::Stubs.new
      stubs.get("/api/2.0/export") { [200, {}, mixpanel_export(*events)] }
      @mixpanel_stubs = stubs
      Mixpanel::SyncService.call(days: 1, to: date, client: mixpanel_client)
    end
  end

  # A page view, at noon on the day unless timed, in a session and from a
  # browser of its own unless named.
  def mixpanel_view(date, path, session: SecureRandom.hex(4), device: session, country: "IN", time: Time.zone.parse("#{date.iso8601} 12:00"), **properties)
    mixpanel_event("page_viewed", time: time, path: path, session_id: session,
      "$device_id" => device, "distinct_id" => "$device:#{device}", mp_country_code: country, **properties)
  end
end

RSpec.configure { |config| config.include MixpanelStoreHelpers }
