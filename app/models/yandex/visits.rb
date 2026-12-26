# encoding: UTF-8

module Yandex
  # By the referring site, as Mixpanel names only Google, Bing, Yahoo and
  # DuckDuckGo as search engines.
  class Visits < EngineVisits
    # The search hosts alone, so a visit from Yandex's mail or Webmaster
    # isn't read as a search.
    HOSTS = /\A(www\.)?(yandex(\.[a-z]{2,3}){1,2}|ya\.ru)\z/i

    private

    def arrivals(sessions)
      sessions.where(referring_domain: HOSTS)
    end
  end
end
