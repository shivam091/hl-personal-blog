# encoding: UTF-8

module Mixpanel
  module Exports
    class Overview < Base
      TABLES = {
        "daily" => ["Daily figures", "Visitors, sessions, page views, engaged and goal sessions and reading seconds for each day"],
        "summary" => ["Headline figures", "The period's figures from the tiles at the top"],
        "visit-quality" => ["Visit quality", "Sessions each day that reached a goal, were engaged without one, or bounced, as the chart stacks them"],
        "sources" => ["Sources", "Sessions, engagement and goals by the blog's grouping of where visits came from"],
        "landing-pages" => ["Landing pages", "Sessions, engagement and goals by the page a visit began on"],
        "countries" => ["Countries", "Sessions, engagement and goals by country, by its two-letter code"],
        "conversions" => ["What visits achieved", "Sessions and visitors that did each thing worth counting"],
        "devices" => ["Devices", "Sessions by device"],
        "browsers" => ["Browsers", "Sessions and engagement by browser"],
        "hours" => ["Sessions by hour", "Sessions by the hour they started, in the blog's time zone"],
        "weekdays" => ["Sessions by weekday", "Sessions by the day of the week they started"],
        "routes" => ["Common routes", "The first pages of each visit that went on past one, every route"]
      }.freeze

      # The key "daily" names this tab's first export, so the helper it would hide is kept by another name.
      alias_method :by_day, :daily
      private :by_day

      def daily(csv)
        by_day(csv, {
          "Visitors" => report.daily(:visitors),
          "Sessions" => report.daily(:sessions),
          "Page views" => report.daily(:page_views),
          "Engaged sessions" => report.daily(:engaged),
          "Goal sessions" => report.daily(:goals),
          "Engaged seconds" => report.daily(:engaged_seconds)
        })
      end

      def summary(csv)
        now, was = report.totals, previous&.totals
        csv << ["Figure", "Value"]
        csv << ["Visitors", cell(now.visitors, was&.visitors)]
        csv << ["Sessions", cell(now.sessions, was&.sessions)]
        csv << ["Page views", cell(now.page_views, was&.page_views)]
        csv << ["Engagement rate", cell(rate(now.engagement_rate), rate(was&.engagement_rate))]
        csv << ["Reading per session (s)", cell(seconds(now.seconds_per_session), seconds(was&.seconds_per_session))]
        csv << ["Pages per session", cell(now.pages_per_session&.round(2), was&.pages_per_session&.round(2))]
        csv << ["Returning visitors", cell(rate(report.returning_share), rate(previous&.returning_share))]
        csv << ["Goal sessions", cell(now.goals, was&.goals)]
      end

      # As the chart stacks them, so the three add up to the day's sessions.
      def visit_quality(csv)
        goals, engaged, sessions = report.daily(:goals), report.daily(:engaged), report.daily(:sessions)
        by_day(csv, {
          "Reached a goal" => goals,
          "Engaged" => engaged.zip(goals).map do |all, goal|
            all && all - goal.to_i
          end,
          "Bounced" => sessions.zip(engaged).map do |all, kept|
            all && all - kept.to_i
          end
        })
      end

      def sources(csv) = by(csv, "Source") do |report|
        report.breakdown(:source)
      end

      def landing_pages(csv) = by(csv, "Page") do |report|
        report.landing_pages(limit: nil)
      end

      def countries(csv) = by(csv, "Country") do |report|
        report.breakdown(:country)
      end

      def conversions(csv)
        did = ->(session) { session.conversions.any? }
        done, done_before = report.total(&did), previous&.total(&did)
        earlier = if previous
          previous.conversions.to_h do |key, _, count, people|
            [key, [count, people]]
          end
        else
          {}
        end
        csv << ["Did", "Sessions", "Visitors", "Of sessions"]
        # A session that did several things is counted once in the total.
        csv << ["Total", cell(done.sessions, done_before&.sessions), cell(done.visitors, done_before&.visitors),
          cell(share(done.sessions, report), (share(done_before.sessions, previous) if done_before))]
        report.conversions.each do |key, label, count, people|
          count_before, people_before = earlier[key]
          csv << [label, cell(count, count_before), cell(people, people_before),
            cell(share(count, report), (share(count_before, previous) if count_before))]
        end
      end

      def devices(csv)
        before = previous ? previous.breakdown(:device).index_by(&:key) : {}
        csv << ["Device", "Sessions"]
        report.breakdown(:device).each do |row|
          csv << [row.key.to_s.humanize, cell(row.sessions, before[row.key]&.sessions)]
        end
      end

      def browsers(csv) = by(csv, "Browser", goals: false) do |report|
        report.breakdown(:browser)
      end

      def hours(csv)
        before = previous&.by_hour.to_h
        csv << ["Hour", "Sessions"]
        report.by_hour.each do |hour, count|
          csv << [format("%02d:00", hour), cell(count, before[hour])]
        end
      end

      def weekdays(csv)
        before = previous&.by_weekday.to_h
        csv << ["Weekday", "Sessions"]
        report.by_weekday.each do |day, count|
          csv << [day, cell(count, before[day])]
        end
      end

      def routes(csv)
        routes = report.paths(limit: nil)
        before = previous&.paths(limit: nil).to_h
        csv << ["Route", "Sessions"]
        csv << ["Total", cell(routes.sum(&:last), (before.values.sum if previous))]
        routes.each do |route, count|
          csv << [route.join(" → "), cell(count, before[route])]
        end
      end

      private

      # Totalled over every session, so the total holds whatever rows the table
      # leaves out.
      def by(csv, label, goals: true, &rows)
        before = previous ? rows.(previous).index_by(&:key) : {}
        csv << [label, "Sessions", "Engagement rate", *("Goal sessions" if goals)]
        [
          ["Total", report.totals, previous&.totals],
          *rows.(report).map { |row| [row.key, row, before[row.key]] }
        ].each do |name, row, was|
          csv << [name, cell(row.sessions, was&.sessions), cell(rate(row.engagement_rate), rate(was&.engagement_rate)),
            *(cell(row.goals, was&.goals) if goals)]
        end
      end

      def share(count, of)
        rate(count.fdiv(of.totals.sessions)) if of.totals.sessions.positive?
      end
    end
  end
end
