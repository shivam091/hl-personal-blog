# encoding: UTF-8

module Mixpanel
  # Bots that run a real browser and never say so, which Mixpanel's own detection misses. Judged by the visit rather
  # than the event, since one event says too little. The sign is kept, not only a yes, so a wrong call can be traced.
  module LikelyBot
    # What headless browsers open at, and no display people read on is square.
    SCREENS = %w[800×600 1280×1280 2000×2000].freeze
    # Towns whose traffic is mostly the data centre there. Readers live in some of them too, so a town alone isn't enough.
    TOWNS = {
      "US" => [
        "Altoona", "Ashburn", "Boardman", "Boydton", "Council Bluffs", "DeKalb", "Eagle Mountain", "Forest City", "Fort Worth", "Gallatin",
        "Hillsboro", "Huntsville", "Lenoir", "Los Lunas", "Moncks Corner", "New Albany", "Papillion", "Prineville", "Quincy", "Sandston",
        "Social Circle", "Springfield", "The Dalles"
      ],
      "IE" => ["Clonee"],
      "SE" => ["Luleå"]
    }.freeze
    SIGNS = {
      "screen" => "headless browser's screen size",
      "town" => "brief visit from a data centre town"
    }.freeze

    class << self
      # A second page or something done is a reader wherever they are, as losing a real one costs more than keeping a bot.
      def sign(visit)
        return if visit[:page_views].to_i > 1 || visit[:conversions].present?
        return "screen" if SCREENS.include?(visit[:screen])

        if TOWNS.fetch(visit[:country], []).include?(visit[:city]) &&
          visit[:engaged_seconds].to_i < Session::ENGAGED_SECONDS
          "town"
        end
      end
    end
  end
end
