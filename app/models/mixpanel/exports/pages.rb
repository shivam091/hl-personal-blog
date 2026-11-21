# encoding: UTF-8

module Mixpanel
  module Exports
    # Every export keeps to the pages searched for, as the tables do, so a search's CSV holds what the page showed.
    class Pages < Base
      TABLES = {
        "pages" => ["Pages", "Every page's views, visitors, entrances, exit rate, reading time, scroll and read-through"],
        "drop-off" => ["Where readers drop off", "Share of each page's read views reaching each point down it, and the section most stopped in"],
        "landing-pages" => ["Landing pages", "Every page a visit began on, with bounce rate, pages per session and goals"],
        "exits" => ["Where visits end", "Every page a visit ended on, and the share of its views that were the visit's last"],
        "least-read" => ["Least read through", "Pages with enough read views, those read to the end least first"],
        "dwell" => ["How long entries hold readers", "Views of posts, tutorials and snippets by active reading time"]
      }.freeze

      def pages(csv)
        csv << ["Page", "Title", "Content group", "Views", "Visitors", "Entrances", "Exit rate", "Reading per view (s)", "Mean scroll (%)", "Read through"]
        each_page(kept_pages, report.page_total(&keep_page), (previous.page_total(&keep_page) if previous)) do |name, page, was|
          csv << [name, page.title, page.content_group, cell(page.views, was&.views), cell(page.visitors, was&.visitors),
            cell(page.entrances, was&.entrances), cell(rate(page.exit_rate), rate(was&.exit_rate)),
            cell(seconds(page.seconds_per_view), seconds(was&.seconds_per_view)), cell(scroll(page), scroll(was)),
            cell(rate(page.read_through_rate), rate(was&.read_through_rate))]
        end
      end

      def drop_off(csv)
        milestones = Report::SCROLL_MILESTONES
        read = kept_pages.select { |page| page.engaged_views.positive? }
        csv << [
          "Page",
          "Read views",
          *milestones.map { |percent| "Reached #{percent}%" },
          "Stopped most at"
        ]
        each_page(read, report.page_total(&keep_page), (previous.page_total(&keep_page) if previous)) do |name, page, was|
          heading, count = page.headings.max_by(&:last)
          csv << [name, cell(page.engaged_views, was&.engaged_views),
            *milestones.map do |percent|
              cell(rate(page.reached_share(percent)), rate(was&.reached_share(percent)))
            end,
            ("##{heading} (#{count})" if heading)]
        end
      end

      def landing_pages(csv)
        landed = match && ->(session) { match.(session.landing_path) }
        before = if previous
          previous.landing_pages(limit: nil).index_by(&:key)
        else
          {}
        end
        csv << ["Page", "Sessions", "Bounce rate", "Pages per session", "Goal sessions"]
        [
          ["Total", report.total(&landed), previous&.total(&landed)],
          *matching(report.landing_pages(limit: nil)).map do |row|
            [row.key, row, before[row.key]]
          end
        ]
          .each do |name, row, was|
            csv << [name, cell(row.sessions, was&.sessions), cell(rate(row.bounce_rate), rate(was&.bounce_rate)),
              cell(row.pages_per_session&.round(2), was&.pages_per_session&.round(2)), cell(row.goals, was&.goals)]
          end
      end

      def exits(csv)
        left = match && ->(session) { match.(session.exit_path) }
        before = previous ? previous.exit_pages(limit: nil).index_by(&:key) : {}
        now_pages, earlier_pages = report.pages.index_by(&:path), (previous ? previous.pages.index_by(&:path) : {})
        exits, exits_before = report.total(&left), previous&.total(&left)
        # The total's rate is over the kept pages' views, as the table's Total row reads it.
        total, total_before = report.page_total(&keep_page), (previous.page_total(&keep_page) if previous)
        csv << ["Page", "Exits", "Exit rate"]
        csv << ["Total", cell(exits.sessions, exits_before&.sessions), cell(rate(total.exit_rate), rate(total_before&.exit_rate))]
        matching(report.exit_pages(limit: nil)).each do |row|
          csv << [row.key, cell(row.sessions, before[row.key]&.sessions),
            cell(rate(now_pages[row.key]&.exit_rate), rate(earlier_pages[row.key]&.exit_rate))]
        end
      end

      def least_read(csv)
        least = report.least_read(limit: report.pages.size).select do |page|
          !keep_page || keep_page.(page)
        end
        enough = ->(page) {
          page.engaged_views >= Report::MIN_VIEWS &&
            (!keep_page || keep_page.(page))
        }
        csv << ["Page", "Read through", "Mean scroll (%)", "Reading per view (s)"]
        each_page(least, report.page_total(&enough), (previous.page_total(&enough) if previous)) do |name, page, was|
          csv << [name, cell(rate(page.read_through_rate), rate(was&.read_through_rate)), cell(scroll(page), scroll(was)),
            cell(seconds(page.seconds_per_view), seconds(was&.seconds_per_view))]
        end
      end

      # Over every entry, searched for or not, as the chart is.
      def dwell(csv)
        before = previous&.dwell_buckets.to_h
        csv << ["Active reading", "Views"]
        report.dwell_buckets.each do |bucket, count|
          csv << [bucket, cell(count, before[bucket])]
        end
      end

      private

      def match
        @options[:page_match]
      end

      def keep_page
        return @keep_page if defined?(@keep_page)

        @keep_page = match && ->(page) { match.(page.path) }
      end

      def kept_pages
        keep_page ? report.pages.select(&keep_page) : report.pages
      end

      def matching(rows)
        match ? rows.select { |row| match.(row.key) } : rows
      end

      def each_page(pages, total, total_before)
        earlier = previous ? previous.pages.index_by(&:path) : {}
        yield "Total", total, total_before
        pages.each { |page| yield page.path, page, earlier[page.path] }
      end

      def scroll(page)
        page&.mean_scroll&.round(1)
      end
    end
  end
end
