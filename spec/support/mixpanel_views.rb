# encoding: UTF-8

module MixpanelViewsHelpers
  # Stored straight, as the counts are all a comparison reads and a page's
  # hundred views would otherwise take a hundred saves.
  def mixpanel_views(path, count, date:, bot: false)
    return if count.zero?

    Mixpanel::Event.collection.insert_many(Array.new(count) do
      {
        _id: SecureRandom.hex(12),
        name: Mixpanel::Event::PAGE_VIEW,
        date: Date.mongoize(date),
        time: date.in_time_zone.change(hour: 12),
        path: path,
        bot: bot
      }
    end)
  end

  # A day Mixpanel synced without a single view, so it reads as none rather than unknown.
  def mixpanel_synced(date)
    Mixpanel::Event.create!(
      _id: SecureRandom.hex(12),
      name: Mixpanel::Event::SESSION_START,
      date: date,
      time: date.in_time_zone.change(hour: 12),
      bot: false
    )
  end
end

RSpec.configure { |config| config.include MixpanelViewsHelpers }
