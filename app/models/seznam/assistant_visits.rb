# encoding: UTF-8

module Seznam
  # Apart from the search visits, as an answer that names the blog says
  # nothing about how it ranks.
  class AssistantVisits < EngineVisits
    private

    def arrivals(sessions)
      sessions.where(referring_domain: Mixpanel::AiAssistants::PATTERNS.fetch("Seznam Asistent"))
    end
  end
end
