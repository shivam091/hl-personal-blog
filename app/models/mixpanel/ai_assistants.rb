# encoding: UTF-8

module Mixpanel
  # Visits from AI chat assistants, which Search Console's Generative AI
  # report can't see since they're not Google's: known by the referring
  # site, or by the utm_source an assistant tags its links with.
  class AiAssistants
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

    class << self
      def assistant(value)
        PATTERNS.find { |_, pattern| pattern.match?(value.to_s) }&.first
      end

      def of(session)
        assistant(session.referring_domain) ||
          assistant(session.utm&.dig("source"))
      end
    end
  end
end
