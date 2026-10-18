# encoding: UTF-8

# Stored visits spread over any days, built as a sync would build them, so a
# spec can set periods side by side without an export for each day.
module MixpanelVisitHelpers
  # Each page is a path or a hash of path:, seconds:, scroll:, heading:,
  # group:, category:, tags: and title:; extra events are hashes of name:,
  # path: and props:, sent a moment into the page they name.
  def mixpanel_visit(at:, pages:, id: SecureRandom.hex(6), device_id: "dev-#{id}", country: "IN", source: "direct",
    referring_domain: nil, device: "desktop", events: [])
    time = at
    pages = pages.map { |page| page.is_a?(String) ? {path: page} : page }
    base = {session_id: id, device_id: device_id, distinct_id: "$device:#{device_id}", country: country, device: device,
            referring_domain: referring_domain, initial_source: source}
    stored = [mixpanel_stored_event("session_started", time, base.merge(path: pages.first&.dig(:path), props: {"initial_source" => source}))]
    pages.each_with_index do |page, index|
      view_id = "#{id}-#{index}"
      labels = {path: page[:path], view_id: view_id, page_title: page[:title], content_group: page[:group],
                content_category: page[:category], content_tags: Array(page[:tags])}
      stored << mixpanel_stored_event("page_viewed", time, base.merge(labels))
      events.select { |event| event[:path] == page[:path] }.each do |event|
        stored << mixpanel_stored_event(event[:name], time + 10, base.merge(labels).merge(props: event[:props] || {}))
      end
      if page[:seconds] || page[:scroll]
        stored << mixpanel_stored_event("page_leave", time + 60, base.merge(labels).merge(props: {
          "engaged_seconds" => page[:seconds].to_i, "max_scroll_percent" => page[:scroll].to_i, "last_heading" => page[:heading]
        }.compact))
      end
      time += 2.minutes
    end
    Mixpanel::Event.create!(stored)
    Mixpanel::Session.rebuild([id])
    id
  end

  def mixpanel_stored_event(name, time, attributes)
    {_id: SecureRandom.hex(12), name: name, time: time, date: time.to_date}.merge(attributes)
  end
end

RSpec.configure { |config| config.include MixpanelVisitHelpers }
