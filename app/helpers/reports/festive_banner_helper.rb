# encoding: UTF-8

module Reports
  module FestiveBannerHelper
    # Reflex closes in the warm colour, as they're the ones that say the
    # banner is in the way; closes after a read sit in the calm one.
    CLOSE_SPEED_PARTS = [
      ["Within 3s", ChartsHelper::SHARE_COLORS[1]],
      ["3 to 30s", ChartsHelper::SHARE_COLORS[3]],
      ["After 30s", ChartsHelper::SHARE_COLORS[0]]
    ].freeze

    # Closes in the warm colour against the grey of banners left up, as a
    # close is the answer worth reading and kept open is no answer.
    CLOSED_OR_KEPT_PARTS = [
      ["Closed", ChartsHelper::SHARE_COLORS[1]],
      ["Kept open", ChartsHelper::SHARE_OTHER_COLOR]
    ].freeze
    # Shown leads so the others read as parts of it; seen again sits apart, as
    # those readers had the banner hidden.
    DAILY_LINES = {
      "shown" => "Shown",
      "closed" => "Closed",
      "closed_fast" => "Closed within 3s",
      "suppressed" => "Seen again after closing"
    }.freeze

    def festive_occasion_name(id)
      FestiveBannerStats.occasion_name(id)
    end

    # Only occasions closed at all, as a bar of nothing says nothing about
    # how soon.
    def festive_close_speeds(rows)
      rows.select { |row| row.closed.positive? }.map do |row|
        [
          festive_occasion_name(row.key),
          [row.closed_fast, row.closed_mid, row.closed_slow]
        ]
      end
    end

    def festive_dates(festive)
      festive.period.from.upto(festive.period.to).to_a
    end

    def festive_daily_lines(festive, granularity)
      dates = festive_dates(festive)
      DAILY_LINES.map do |event, name|
        ChartsHelper::Series.new(
          name: name,
          values: granularity.sums(dates, festive.daily(event))
        )
      end
    end

    # Left out where too few banners were shown in a bucket, as one close
    # there would swing the line by ten points or more.
    def festive_close_rates(festive, granularity)
      dates = festive_dates(festive)
      shown = granularity.sums(dates, festive.daily(:shown))
      closed = granularity.sums(dates, festive.daily(:closed))
      shown.zip(closed).map do |banners, closes|
        next unless banners && closes
        next if banners < FestiveBannerStats::MIN_SHOWN_FOR_RATE

        (closes * 100.0 / banners).round(1)
      end
    end

    # Whole bars, so rows of very different sizes compare by share closed.
    def festive_closed_or_kept(rows, &name)
      rows.select { |row| row.shown.positive? }.map do |row|
        [name.call(row.key), [row.closed, row.kept_open]]
      end
    end

    def festive_split_counts(rows, field, &name)
      rows.to_h { |row| [name.call(row.key), row.public_send(field)] }
    end

    # Names what it's a share of, as a bare percentage under a count could be
    # read as a share of anything.
    def festive_share_line(share, of)
      "#{number_to_percentage(share * 100, precision: 1)} of #{of}" if share
    end

    # Banner days against other days, as a plain difference rather than a
    # change: neither side came first, and a rate's gap reads best in points.
    # Coloured by whether banner days come off worse, as that's what the
    # comparison is looked at for.
    def festive_gap(banner, other, format:, lower_is_better:)
      return tag.span("—", class: "text-slate-500") if banner.nil? || other.nil?

      gap = banner - other
      text = case format
      when :percent then "#{number_with_precision(gap * 100, precision: 1)} pts"
      when :score then number_with_precision(gap, precision: 3)
      else number_with_precision(gap, precision: 2)
      end
      # Rounded to nothing, so a sign and a colour would claim a gap there
      # isn't.
      if text.delete("^1-9").empty?
        return tag.span("Same", class: "text-slate-500")
      end

      worse = lower_is_better ? gap.positive? : gap.negative?
      colour = worse ? "text-red-700" : "text-emerald-700"
      tag.span(
        "#{"+" if gap.positive?}#{text}",
        class: ["tabular-nums", colour]
      )
    end
  end
end
