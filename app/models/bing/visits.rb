# encoding: UTF-8

module Bing
  class Visits < EngineVisits
    private

    def arrivals(sessions)
      sessions.where(search_engine: "bing")
    end
  end
end
