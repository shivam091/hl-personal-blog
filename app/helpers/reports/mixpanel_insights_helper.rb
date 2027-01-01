# encoding: UTF-8

module Reports
  module MixpanelInsightsHelper
    SPEED_BANDS = {
      good: ["Good", ChartsHelper::SHARE_COLORS[2]],
      needs_improvement: ["Needs improvement", ChartsHelper::SHARE_COLORS[3]],
      poor: ["Poor", ChartsHelper::SHARE_COLORS[1]]
    }.freeze

    TrendTab = Struct.new(
      :field,
      :label,
      :format,
      :value,
      :previous,
      :hint,
      keyword_init: true
    )

    def mixpanel_trend_tabs(insights)
      previous = insights.previous_totals
      totals = insights.totals
      before = insights.period.previous
      [
        TrendTab.new(
          field: :visitors,
          label: "Visitors",
          format: :count,
          value: totals.visitors,
          previous: previous&.visitors,
          hint: "Distinct readers in Mixpanel sessions, by device, each counted once however often they came."
        ),
        TrendTab.new(
          field: :views,
          label: "Views",
          format: :count,
          value: totals.page_views,
          previous: previous&.page_views,
          hint: "Pages viewed in Mixpanel sessions. Repeated views of a single page are counted."
        ),
        TrendTab.new(
          field: :engagement_rate,
          label: "Engagement rate",
          format: :rate,
          value: totals.engagement_rate,
          previous: previous&.engagement_rate,
          hint: "The share of sessions read for #{Mixpanel::Session::ENGAGED_SECONDS} seconds or more, with 2 or more page views, or with something done, such as a share, a copy, a search or a sign-up."
        ),
        TrendTab.new(
          field: :seconds_per_view,
          label: "Reading time",
          format: :duration,
          value: insights.site_seconds_per_view,
          previous: (insights.site_seconds_per_view(before) if previous),
          hint: "Seconds readers were active on a page, per view whose reading Mixpanel measured."
        ),
        TrendTab.new(
          field: :read_through,
          label: "Read-through rate",
          format: :percent,
          value: insights.site_read_through,
          previous: (insights.site_read_through(before) if previous),
          hint: "Views scrolled #{Mixpanel::Report::READ_THROUGH_PERCENT}% or more down the page, as a share of views whose reading Mixpanel measured."
        ),
        TrendTab.new(
          field: :goals,
          label: "Goal sessions",
          format: :count,
          value: totals.goals,
          previous: previous&.goals,
          hint: "Sessions that subscribed, sent a message, downloaded the résumé or followed a contact link."
        )
      ]
    end

    def mixpanel_trend_series(insights, tab, dates, before, before_dates)
      scale = ->(values) {
        if %i[count duration].include?(tab.format)
          values
        else
          values.map do |value|
            (value * 100).round(2) if value
          end
        end
      }
      now = ChartsHelper::Series.new(
        name: "This period",
        values: scale.(insights.trend(tab.field, dates))
      )
      series = [now]
      if before
        series << ChartsHelper::Series.new(
          name: before.to_s,
          values: scale.(insights.trend(tab.field, before_dates, before)).first(dates.size),
          dashed: true,
          against: now
        )
      end
      series
    end

    # Says why a comparison list is empty, as it's either waiting on a choice or on older figures.
    def mixpanel_compare_note
      if @period.compare?
        "No earlier figures to compare with yet."
      else
        "Pick a comparison in the Compare menu to see these."
      end
    end

    def frustration_series(insights, starts)
      insights.issues_by(starts).each_with_index.map do |(label, values), index|
        ChartsHelper::Series.new(
          name: label,
          values: values,
          color: ChartsHelper::SHARE_COLORS[index + 1]
        )
      end
    end

    # Named for a reader rather than as stored, with none reported said plainly.
    def reader_preference_counts(report)
      report.preferences.transform_values do |rows|
        rows.to_h do |row|
          [row.key == "(none)" ? "Not reported" : row.key.to_s.humanize, row.visitors]
        end
      end
    end

    # So a chart's unit matches the figure its tab shows.
    def mixpanel_trend_unit(tab)
      {count: "", duration: " s"}.fetch(tab.format, "%")
    end

    def speed_scatter_points(points)
      points.map do |point|
        color = SPEED_BANDS.fetch(Google::PageSpeed::Result.rating(:lcp_ms, point.lcp_ms)).last
        ChartsHelper::ScatterPoint.new(
          x: point.lcp_ms / 1000.0,
          y: point.read_through * 100,
          color: color,
          tip: chart_tip(point.page_path, [
            {
              value: "#{number_with_precision(point.lcp_ms / 1000.0, precision: 1)} s",
              name: (point.source == :readers ? "Readers' p75 LCP" : "LCP on a phone"),
              color: color
            },
            {
              value: metric_value(point.read_through, :percent),
              name: "Read to the end"
            },
            {value: number_with_delimiter(point.views), name: "Views"}
          ])
        )
      end
    end

    # So a reader gets a sentence rather than a bare coefficient, which is
    # kept beside it for anyone who wants the figure.
    def speed_correlation_sentence(correlation)
      figure = "(r = #{number_with_precision(correlation, precision: 2)})"
      unless correlation.negative?
        return "Slower pages aren't read to the end any less #{figure}: speed isn't what's losing readers."
      end

      strength = if correlation.abs < 0.2 then "barely" elsif correlation.abs < 0.5 then "somewhat" else "clearly" end
      "Slower pages are #{strength} less often read to the end #{figure}."
    end
  end
end
