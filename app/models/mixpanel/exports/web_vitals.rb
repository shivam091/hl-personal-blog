# encoding: UTF-8

module Mixpanel
  module Exports
    class WebVitals < Base
      PAGES = %w[LCP INP CLS].freeze

      TABLES = {
        "ratings" => ["Ratings", "Each metric's readings and the share rated good, needing improvement and poor"],
        "devices" => ["By device", "Each metric's 75th percentile on desktop, mobile and tablet"],
        **PAGES.to_h do |metric|
          ["pages-#{metric.downcase}", ["Slowest pages: #{metric}", "#{metric}'s 75th percentile on every page with 3 or more readings, slowest first"]]
        end
      }.freeze

      # The metrics are rated against their own thresholds, so only the readings add up across them: the shares of
      # all metrics together would mean nothing, and are left blank.
      def ratings(csv)
        csv << ["Metric", "Readings", "Good", "Needs work", "Poor"]
        csv << ["Total", cell(report.vitals.sum(&:count), previous&.vitals&.sum(&:count)), nil, nil, nil]
        report.vitals.each do |vital|
          before = was[vital.metric]
          csv << [
            vital.metric,
            cell(vital.count, before&.count),
            *%w[good needs-improvement poor].map do |rating|
              cell(rate(vital.share(rating)), rate(before&.share(rating)))
            end
          ]
        end
      end

      def devices(csv)
        before = if previous
          previous.vital_devices.to_h.transform_values do |list|
            list.index_by(&:metric)
          end
        else
          {}
        end
        csv << ["Device", *Event::WEB_VITALS.map { |metric| heading(metric) }]
        csv << [
          "All devices",
          *report.vitals.map do |vital|
            p75(vital.metric, vital.p75, was[vital.metric]&.p75)
          end
        ]
        report.vital_devices.each do |device, list|
          csv << [
            device.humanize,
            *list.map do |vital|
              p75(vital.metric, vital.p75, before.dig(device, vital.metric)&.p75)
            end
          ]
        end
      end

      PAGES.each do |metric|
        define_method(:"pages_#{metric.downcase}") { |csv| pages(csv, metric) }
      end

      private

      def pages(csv, metric)
        vital, before = report.vitals.find { |item| item.metric == metric }, was[metric]
        was_pages = if previous
          previous.vital_pages(metric, limit: nil).to_h do |path, count, value|
            [path, [count, value]]
          end
        else
          {}
        end
        csv << ["Page", "Readings", heading(metric)]
        csv << ["All pages", cell(vital.count, before&.count), p75(metric, vital.p75, before&.p75)]
        report.vital_pages(metric, limit: nil).each do |path, count, value|
          was_count, was_p75 = was_pages[path]
          csv << [path, cell(count, was_count), p75(metric, value, was_p75)]
        end
      end

      def was
        @was ||= previous ? previous.vitals.index_by(&:metric) : {}
      end

      def heading(metric) = metric == "CLS" ? "CLS p75" : "#{metric} p75 (ms)"

      # Rounded as the page shows it: CLS is a score, the others whole milliseconds.
      def p75(metric, value, earlier)
        round = ->(figure) {
          figure && (metric == "CLS" ? figure.round(3) : figure.round)
        }
        cell(round.(value), round.(earlier))
      end
    end
  end
end
