# encoding: UTF-8

module Mixpanel
  module Exports
    class Conversions < Base
      include Funnel

      TABLES = {
        "reading-funnel" => ["From reading to subscribing", "Sessions at each step that took every step before it, as the funnel shows them"],
        "goals" => ["What visits achieved", "Sessions and visitors reaching each goal"],
        "newsletter-form" => ["Newsletter form", "Sessions at each step with the newsletter form, and those that got an error"],
        "newsletter-sources" => ["Where the newsletter form works", "Every place the newsletter form showed: seen, submitted and the rate"],
        "newsletter-errors" => ["Newsletter form errors", "Every error the newsletter form showed"],
        "contact-form" => ["Contact form", "Sessions at each step with the contact form, and those that got an error"],
        "contact-sources" => ["Where the contact form works", "Every place the contact form showed: seen, submitted and the rate"],
        "contact-errors" => ["Contact form errors", "Every error the contact form showed"],
        "goal-sources" => ["Goals by source", "Every source with a goal reached"],
        "goal-landing-pages" => ["Goals by landing page", "Every landing page with a goal reached"],
        "subscriber-reads" => ["Read in the visit that subscribed", "Every page read in a visit that subscribed"],
        "contact-origin" => ["Pages that led to a message", "Every entry a message was sent from"]
      }.freeze

      CONVERTED = ->(session) { session.conversions.any? }
      SUBSCRIBED = ->(session) { session.conversions.include?("newsletter") }

      def reading_funnel(csv) = funnel(csv, "Step", "Sessions", report.reading_funnel, previous&.reading_funnel)

      def goals(csv)
        did = report.total(&CONVERTED)
        was_did = previous&.total(&CONVERTED)
        was = if previous
          previous.conversions.to_h do |key, _, count, people|
            [key, [count, people]]
          end
        else
          {}
        end
        csv << ["Did", "Sessions", "Visitors"]
        csv << ["Total", cell(did.sessions, was_did&.sessions), cell(did.visitors, was_did&.visitors)]
        report.conversions.each do |key, label, count, people|
          csv << [label, cell(count, was.dig(key, 0)), cell(people, was.dig(key, 1))]
        end
      end

      def newsletter_form(csv) = form_steps(csv, "newsletter")

      def newsletter_sources(csv) = form_sources(csv, "newsletter")

      def newsletter_errors(csv) = form_errors(csv, "newsletter")

      def contact_form(csv) = form_steps(csv, "contact")

      def contact_sources(csv) = form_sources(csv, "contact")

      def contact_errors(csv) = form_errors(csv, "contact")

      # Totalled over every source that converted, as the page totals it, so the earlier total covers the same sources.
      def goal_sources(csv)
        rows = report.goal_sources
        keys = rows.map(&:key).to_set
        from = ->(session) {
          keys.include?(session.source.presence || "(none)")
        }
        breakdown(csv, "Source", rows, total: report.total(&from), before_rows: previous&.breakdown(:source), before_total: previous&.total(&from))
      end

      def goal_landing_pages(csv)
        rows = report.goal_landing_pages(limit: nil)
        keys = rows.map(&:key).to_set
        landed = ->(session) {
          keys.include?(session.landing_path.presence || "(none)")
        }
        breakdown(csv, "Page", rows, total: report.total(&landed), before_rows: previous&.breakdown(:landing_path), before_total: previous&.total(&landed))
      end

      def subscriber_reads(csv)
        was = previous ? previous.subscriber_reads(limit: nil).to_h : {}
        csv << ["Page", "Sessions"]
        csv << ["Total", cell(report.total(&SUBSCRIBED).sessions, previous&.total(&SUBSCRIBED)&.sessions)]
        report.subscriber_reads(limit: nil).each do |path, count|
          csv << [path, cell(count, was[path])]
        end
      end

      def contact_origin(csv)
        counted(csv, "Entry", "Messages", "contact_form_submitted", :attributed_source_page_slug)
      end

      private

      # The page charts the steps without the error, which it gives on its own, so the error follows as its own row.
      def form_steps(csv, form)
        steps = report.form_steps(form)
        funnel(csv, "Step", "Sessions", steps.reject do |step, _|
          step == "Error"
        end)
        csv << ["Error", steps.to_h["Error"]]
      end

      def form_sources(csv, form)
        by_source = report.forms_by_source(form, limit: nil)
        was = previous&.forms_by_source(form, limit: nil)
        seen, sent = %w[seen submitted].map do |step|
          report.counted_total("#{form}_form_#{step}").first
        end
        seen_was, sent_was = %w[seen submitted].map do |step|
          previous&.counted_total("#{form}_form_#{step}")&.first
        end
        csv << ["Form", "Seen", "Submitted", "Rate"]
        csv << ["Total", cell(seen, seen_was), cell(sent, sent_was), cell(rate(ratio(sent, seen)), (rate(ratio(sent_was, seen_was)) if previous))]
        (by_source["seen"].keys | by_source["submitted"].keys).each do |source|
          seen = by_source["seen"][source].to_i
          sent = by_source["submitted"][source].to_i
          before_seen = was&.dig("seen", source)
          before_sent = was&.dig("submitted", source)
          csv << [source.humanize, cell(seen, before_seen), cell(sent, before_sent),
            cell(rate(ratio(sent, seen)), (rate(ratio(before_sent.to_i, before_seen)) if was))]
        end
      end

      def form_errors(csv, form)
        counted(csv, "Error shown", "Times", "#{form}_form_error", :error_message)
      end

      # The total first, so the CSV reads as the page's tables do.
      def counted(csv, label, unit, name, by)
        was = if previous
          previous.counted(name, by: by, limit: nil).to_h do |value, count, _|
            [value, count]
          end
        else
          {}
        end
        csv << [label, unit]
        csv << ["Total", cell(report.counted_total(name).first, previous&.counted_total(name)&.first)]
        report.counted(name, by: by, limit: nil).each do |value, count, _|
          csv << [value, cell(count, was[value])]
        end
      end

      def ratio(part, whole)
        part.fdiv(whole) if part && whole&.positive?
      end
    end
  end
end
