# encoding: UTF-8

module Reports
  module NewslettersHelper
    LIST_SIZE_HINT = "Everyone subscribed now, whatever the period."
    UNDELIVERED_HINT = "Emails sent in the period that still failed, waiting to be sent again from " \
      "Feed entries. A resend that gets through takes them off."
    NO_UNSUBSCRIBES_NOTE = "No unsubscribes recorded yet; the blog keeps one for each reader who " \
      "leaves from now on."
    # Has to follow the order of NewsletterEngagement::PARTS, or a part takes
    # another's colour.
    MAIL_PART_COLORS = [
      *ChartsHelper::SHARE_COLORS.values_at(0, 1),
      ChartsHelper::SHARE_OTHER_COLOR,
      ChartsHelper::SHARE_COLORS[3]
    ].freeze

    def undelivered_change(undelivered, before, sent:)
      tries = sent + undelivered
      if tries.positive?
        share = "#{number_to_percentage(undelivered * 100.0 / tries, precision: 1)} of tries"
      end

      safe_join(
        [
          metric_change(undelivered, before, DashboardHelper::LOWER_IS_BETTER),
          share
        ].compact,
        " · "
      )
    end

    def signup_change_class(change)
      if change.positive?
        "text-emerald-700"
      elsif change.negative?
        "text-red-700"
      end
    end

    def sends_chart(sends, per:)
      stacked_chart(
        sends.map(&:start),
        [
          ChartsHelper::Series.new(
            name: "Delivered",
            values: sends.map(&:sent),
            color: ChartsHelper::SHARE_COLORS[2]
          ),
          ChartsHelper::Series.new(
            name: "Undelivered",
            values: sends.map(&:undelivered),
            color: ChartsHelper::SHARE_COLORS[1]
          )
        ],
        y_title: "Emails",
        label: "New-entry emails per #{per}, delivered and still undelivered",
        per: per
      )
    end

    def stays_chart(stays)
      rows = stays.reject do |band, count|
        band == NewsletterAudience::UNKNOWN_STAY && count.zero?
      end

      ranking_chart(
        rows.map do |band, count|
          [band, count, "bg-slate-600", ChartsHelper::BAR_COLOR]
        end,
        total: stays.values.sum,
        x_title: "Readers",
        y_title: "Stayed",
        label: "Readers who left in the period by how long they'd been subscribed"
      )
    end

    def mail_split_chart(rows)
      split_bars(
        rows.map { |row| [row.entry.name, row.parts] },
        parts: NewsletterEngagement::PARTS.zip(MAIL_PART_COLORS),
        links: rows.to_h do |row|
          [row.entry.name, feed_entry_path(row.entry.url)]
        end,
        label: "Each new-entry mail split into clicked, opened, not opened and bounced"
      )
    end

    def mail_rate(rate, before)
      return unless rate

      parts = [
        tag.span(metric_value(rate, :percent), class: "block text-xs text-slate-500")
      ]
      if before
        parts << row_change(rate, before, DashboardHelper::HIGHER_IS_BETTER)
      end
      safe_join(parts, "\n")
    end

    def unreported_mail_note(count)
      return unless count.positive?

      "#{pluralize(count, "mail")} sent before Brevo began posting events " \
        "#{is_or_are(count)} left out."
    end
  end
end
