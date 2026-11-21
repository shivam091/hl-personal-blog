# encoding: UTF-8

module Mixpanel
  module Exports
    class Issues < Base
      KINDS = {
        "rage_click" => ["Rage clicks", "Element"],
        "dead_click" => ["Dead clicks", "Element"],
        "js_error" => ["Script errors", "Error"]
      }.freeze

      TABLES = KINDS.to_h do |kind, (title, target)|
        [kind.dasherize, [title, "Every #{target.downcase} and page with #{title.downcase}, its count, visitors and the sessions it happened in"]]
      end.freeze

      KINDS.each_key do |kind|
        define_method(kind) { |csv| issues(csv, kind) }
      end

      private

      # Sessions are listed by ID as the page links them; its replay links are left out, as the page keeps only
      # three per row and they open in Mixpanel, not from a spreadsheet.
      def issues(csv, kind)
        was = if previous
          previous.issues(kind).index_by { |issue| [issue.path, issue.target] }
        else
          {}
        end
        csv << [KINDS[kind].last, "Page", "Count", "Visitors", "Sessions", "Session IDs"]
        total, earlier = report.issue_total(kind), previous&.issue_total(kind)
        csv << ["Total", nil, cell(total.count, earlier&.count), cell(total.visitors, earlier&.visitors), total.sessions.size, nil]
        report.issues(kind).each do |issue|
          before = was[[issue.path, issue.target]]
          csv << [issue.target, issue.path, cell(issue.count, before&.count), cell(issue.visitors, before&.visitors),
            issue.sessions.size, issue.sessions.join(" ")]
        end
      end
    end
  end
end
