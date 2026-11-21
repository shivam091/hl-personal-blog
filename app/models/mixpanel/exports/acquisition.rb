# encoding: UTF-8

module Mixpanel
  module Exports
    class Acquisition < Base
      TABLES = {
        "sources" => ["Sources", "Sessions by the blog's grouping of where they came from, as the chart and table show them"],
        "referrers" => ["Referring sites", "Every site that sent a visit"],
        "campaigns" => ["Campaigns", "Every tagged link's utm_source / utm_medium / utm_campaign"],
        "search-engines" => ["Search engines", "Visits from each search engine"],
        "ai-assistants" => ["AI assistants", "Visits from each chat assistant"],
        "countries" => ["Countries", "Every country, by its two-letter code"],
        "landing-pages" => ["Landing pages", "Every page a visit began on"]
      }.freeze

      TAGGED = ->(session) { session.utm.present? }
      ENGINE = ->(session) { session.search_engine.present? }
      ASSISTANT = ->(session) { AiAssistants.of(session) }

      def sources(csv) = by(csv, "Source") { |report| report.breakdown(:source) }

      def referrers(csv) = by(csv, "Site") { |report| report.referrers(limit: nil) }

      def campaigns(csv) = by(csv, "Campaign", TAGGED) { |report| report.campaigns(limit: nil) }

      def search_engines(csv) = by(csv, "Engine", ENGINE) { |report| report.breakdown(:search_engine).reject { |row| row.key == "(none)" } }

      def ai_assistants(csv) = by(csv, "Assistant", ASSISTANT, &:ai_assistants)

      def countries(csv) = by(csv, "Country") { |report| report.breakdown(:country) }

      def landing_pages(csv) = by(csv, "Page") { |report| report.landing_pages(limit: nil) }

      private

      # Totalled over only the sessions the table covers, or the total wouldn't
      # match its rows.
      def by(csv, label, keep = nil, &rows)
        breakdown(csv, label, rows.(report), total: report.total(&keep),
          before_rows: (rows.(previous) if previous), before_total: previous&.total(&keep))
      end
    end
  end
end
