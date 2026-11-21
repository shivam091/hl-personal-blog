# encoding: UTF-8

module Mixpanel
  module Exports
    class Retention < Base
      include Funnel

      TABLES = {
        "cohorts" => ["New visitors coming back", "Each week's new visitors and how many came back in each week after, as the grid shows them"],
        "stickiness" => ["Days each visitor came", "Visitors by how many of the period's days they came"],
        "new-returning" => ["New and returning", "Sessions, engagement and goals of returning visitors and first visits"]
      }.freeze

      RETURNING = ->(session) { session.returning? }
      FIRST_VISIT = ->(session) { !session.returning? }

      # Blank where a week hasn't happened yet for its cohort, as the grid leaves it.
      def cohorts(csv)
        weeks = 1...Report::RETENTION_WEEKS
        csv << [
          "First week",
          "Visitors",
          *weeks.flat_map { |week| ["Week #{week} back", "Week #{week} share"] }
        ]
        report.cohorts.each do |cohort|
          csv << [
            cohort.week.iso8601,
            cohort.visitors,
            *weeks.flat_map do |week|
              [cohort.returned[week], rate(cohort.retention(week))]
            end
          ]
        end
      end

      def stickiness(csv)
        funnel(
          csv,
          "Days came",
          "Visitors",
          report.stickiness.map do |count, visitors|
            ["#{count} #{"day".pluralize(count)}", visitors]
          end
        )
      end

      def new_returning(csv)
        csv << ["Visits", "Sessions", "Engagement rate", "Goal sessions"]
        [["Total", nil], ["Returning", RETURNING], ["First visits", FIRST_VISIT]].each do |label, keep|
          row = report.total(&keep)
          was = previous&.total(&keep)
          csv << [label, cell(row.sessions, was&.sessions), cell(rate(row.engagement_rate), rate(was&.engagement_rate)), cell(row.goals, was&.goals)]
        end
      end
    end
  end
end
