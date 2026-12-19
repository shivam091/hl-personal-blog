# encoding: UTF-8

module Seznam
  # By the referring site, as Mixpanel doesn't count Seznam as a search engine.
  class Visits < EngineVisits
    # The search host alone, so a visit from Seznam's mail or news isn't read
    # as a search.
    HOSTS = /\A(www\.)?search\.seznam\.cz\z/i

    private

    def arrivals(sessions)
      sessions.where(referring_domain: HOSTS)
    end
  end
end
