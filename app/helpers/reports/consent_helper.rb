# encoding: UTF-8

module Reports
  module ConsentHelper
    CONSENT_STATE_LABELS = {
      "granted" => "Accepted",
      "denied" => "Declined",
      "pending" => "Banner due, not yet answered",
      "default" => "No banner needed",
      "unresolved" => "Region not known before the view was sent",
      "unset" => "Unknown (before pending/default split)"
    }.freeze
    BANNER_ANSWER_PARTS = [
      ["Accepted", ChartsHelper::SHARE_COLORS[0]], ["Declined", ChartsHelper::SHARE_COLORS[1]], ["No answer", ChartsHelper::SHARE_OTHER_COLOR]
    ].freeze
    # Shares read as percentages; banners per view is a plain rate, so it keeps its decimals.
    PERCENT_FLAG_FIELDS = %i[mixpanel_ratio no_answer_share].freeze

    # The change leads, as it's what a comparison is opened for; what the figure
    # is a share of follows as context.
    def consent_tile_lines(*parts)
      parts = parts.compact
      safe_join(parts, tag.span(" · ", class: "text-slate-500")) if parts.any?
    end

    def banner_health_rows(health, before)
      higher, lower = DashboardHelper::HIGHER_IS_BETTER, DashboardHelper::LOWER_IS_BETTER
      per_banner = health.pending_per_banner
      unknown = health.unknown_country_share
      [
        ["Banners shown", number_with_delimiter(health.shown), (row_change(health.shown, before.shown, higher) if before),
         "One per browser session."],
        ["Views while the banner was due", number_with_delimiter(health.pending_views),
         (row_change(health.pending_views, before.pending_views, lower) if before),
         "From readers in the EEA, UK or Switzerland, or with no known country, who hadn't answered."],
        ["Such views per banner", per_banner ? number_with_delimiter(per_banner.round(1)) : "—",
         (row_change(per_banner, before.pending_per_banner, lower) if before&.pending_per_banner && per_banner),
         "A few pages per session is normal; a figure that keeps climbing means the banner stopped appearing."],
        ["Views with no country", metric_value(unknown, :percent),
         (row_change(unknown, before.unknown_country_share, lower) if before&.unknown_country_share && unknown),
         "These readers are asked too, as they could be anywhere; a high share means their country isn't being found."]
      ]
    end

    def consent_state_counts(counts)
      ConsentStats::STATE_NAMES.to_h { |state, name| [name, counts[state]] }
    end

    def banner_funnel_steps(row)
      [["Banner shown", row.shown], ["Answered", row.answered], ["Accepted", row.granted]]
    end

    def banner_counts_by_country(rows, field)
      rows&.to_h { |row| [row.country, row.public_send(field)] }
    end

    def percent_flag_measure?(measure)
      PERCENT_FLAG_FIELDS.include?(measure.field)
    end

    def flag_measure_values(values, percent)
      values.map do |value|
        (percent ? (value * 100).round(1) : value.round(2)) unless value.nil?
      end
    end

    # Only days Mixpanel has figures for, so a day it hasn't synced doesn't read
    # as Mixpanel missing every view.
    def mixpanel_view_shares(granularity, dates, ours, theirs)
      known = ours.zip(theirs).map { |views, seen| views unless seen.nil? }
      granularity.sums(dates, known).zip(granularity.sums(dates, theirs)).map do |views, seen|
        if views && seen && views >= ViewComparison::MIN_VIEWS
          (seen * 100.0 / views).round(1)
        end
      end
    end
  end
end
