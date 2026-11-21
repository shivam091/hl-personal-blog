# encoding: UTF-8

module Mixpanel
  module Exports
    class Search < Base
      TABLES = {
        "terms" => ["Search terms", "Every term searched for, with its sessions, mean results shown and share that found nothing"],
        "not-found" => ["Searched for but not found", "Every term that found nothing at least once, most often first"]
      }.freeze

      def terms(csv)
        total, earlier = report.search_total, previous&.search_total
        csv << ["Term", "Searches", "Sessions", "Mean results", "Found nothing"]
        [
          ["Total", total, earlier],
          *report.search_terms.map { |term| [term.term, term, was[term.term]] }
        ].each do |name, term, before|
          csv << [name, cell(term.searches, before&.searches), cell(term.sessions, before&.sessions),
            cell(term.results&.round(1), before&.results&.round(1)), cell(rate(term.not_found_share), rate(before&.not_found_share))]
        end
      end

      def not_found(csv)
        csv << ["Term", "Found nothing"]
        csv << ["Total", cell(report.search_total.not_found, previous&.search_total&.not_found)]
        report.search_terms.select { |term| term.not_found.positive? }.sort_by do |term|
          -term.not_found
        end
          .each do |term|
            csv << [term.term, cell(term.not_found, was[term.term]&.not_found)]
          end
      end

      private

      def was
        @was ||= previous ? previous.search_terms.index_by(&:term) : {}
      end
    end
  end
end
