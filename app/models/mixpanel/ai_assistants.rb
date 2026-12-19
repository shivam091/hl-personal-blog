# encoding: UTF-8

module Mixpanel
  # Visits from AI chat assistants, which Search Console's Generative AI
  # report can't see since they're not Google's: known by the referring
  # site, or by the utm_source an assistant tags its links with. Counted in
  # sessions, by the page each began on, so visits add up across pages.
  class AiAssistants < EngineVisits
    ASSISTANTS = {
      "ChatGPT" => {
        hosts: %w[chatgpt.com openai.com],
        names: %w[chatgpt openai]
      },
      "Perplexity" => {hosts: %w[perplexity.ai], names: %w[perplexity]},
      "Gemini" => {
        hosts: %w[gemini.google.com bard.google.com],
        names: %w[gemini]
      },
      "Copilot" => {
        hosts: %w[copilot.microsoft.com copilot.com],
        names: %w[copilot]
      },
      "Claude" => {hosts: %w[claude.ai], names: %w[claude]},
      "DeepSeek" => {hosts: %w[deepseek.com], names: %w[deepseek]},
      "Grok" => {hosts: %w[grok.com], names: %w[grok]},
      "Meta AI" => {hosts: %w[meta.ai], names: []},
      "Mistral" => {hosts: %w[chat.mistral.ai], names: []},
      "Poe" => {hosts: %w[poe.com], names: []},
      "Seznam Asistent" => {hosts: %w[asistent.seznam.cz], names: []}
    }.freeze
    PATTERNS = ASSISTANTS.transform_values do |match|
      alternatives = match[:hosts].map do |host|
        "(?:[a-z0-9-]+\\.)*#{Regexp.escape(host)}"
      end + match[:names].map { |name| Regexp.escape(name) }
      /\A(?:#{alternatives.join("|")})\z/i
    end.freeze

    Figures = Struct.new(:sessions, :engaged_sessions, :key_events) do
      class << self
        def zero = new(0, 0, 0)
      end

      def add(session)
        self.sessions += 1
        self.engaged_sessions += 1 if session.engaged
        self.key_events += session.goals.size
        self
      end

      def engagement_rate
        sessions.zero? ? 0.0 : engaged_sessions.fdiv(sessions)
      end
    end

    class << self
      def assistant(value)
        PATTERNS.find { |_, pattern| pattern.match?(value.to_s) }&.first
      end

      def of(session)
        assistant(session.referring_domain) ||
          assistant(session.utm&.dig("source"))
      end
    end

    def totals(within = period)
      sessions(within).each_with_object(Figures.zero) do |session, sum|
        sum.add(session)
      end
    end

    # Only with Mixpanel synced from before the period compared with, so a
    # period before the first sync doesn't read as a jump from nothing.
    def previous_totals
      totals(period.previous) if Event.where(:date.lte => period.previous.from).exists?
    end

    def by_assistant(within = period)
      sessions(within).each_with_object(Hash.new do |hash, name|
        hash[name] = Figures.zero
      end) { |session, sums| sums[self.class.of(session)].add(session) }
        .sort_by { |name, figures| [-figures.sessions, name] }
    end

    private

    def sessions(within)
      @sessions ||= {}
      @sessions[within.key] ||= within.apply(Session.human).only(:date, :referring_domain, :utm, :engaged, :conversions, :landing_path)
        .select { |session| self.class.of(session) }
    end
  end
end
