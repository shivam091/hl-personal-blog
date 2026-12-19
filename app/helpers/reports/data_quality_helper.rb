# encoding: UTF-8

module Reports
  module DataQualityHelper
    # One hue, since the steps are degrees of one thing rather than kinds; darker plainly reads as more.
    ENGAGEMENT_COLORS = %w[#9ec5f4 #3987e5 #184f95 #0b2447].freeze

    # Only the base can be read straight off the axis, so it goes to the surest sign of a reader.
    def engagement_step_series(engaged, granularity, dates)
      EngagedViews::STEPS.zip(ENGAGEMENT_COLORS).reverse.map do |(step, name), color|
        ChartsHelper::Series.new(
          name: name,
          values: granularity.sums(dates, engaged.furthest_daily(step)),
          color: color
        )
      end
    end

    COVERAGE_SHADES = {
      present: "bg-slate-600",
      missing: "bg-amber-200",
      before: "bg-slate-100",
      quiet: "bg-slate-300"
    }.freeze

    def missing_days_class(missing, recorded:)
      case
      when !recorded
        "text-slate-500"
      when missing.zero?
        "text-emerald-700"
      else
        "text-amber-700"
      end
    end

    def coverage_sources(search, within, blog_daily)
      bing = Bing::Stat.site_totals
      yandex = Yandex::Stat.site_totals
      [
        DayCoverage.new(
          "Blog views",
          blog_daily.each_with_index.filter_map do |count, index|
            (within.from + index) if count&.positive?
          end
        ),
        DayCoverage.new("Search Console", search.days_with_data(within)),
        # Neither has anything from before the site was added there, so those days aren't missing.
        DayCoverage.new(
          "Bing",
          within.apply(bing).distinct(:date).map(&:to_date),
          tally: true,
          since: bing.min(:date)&.to_date
        ),
        DayCoverage.new(
          "Yandex",
          within.apply(yandex).distinct(:date).map(&:to_date),
          tally: true,
          since: yandex.min(:date)&.to_date
        ),
        DayCoverage.new(
          "reCAPTCHA",
          within.apply(Google::Recaptcha::Stat).distinct(:date).map(&:to_date)
        ),
        *DayCoverage.tallies(within)
      ]
    end

    # Mixpanel's count against the blog's, signed so a shortfall reads apart from a surplus.
    def signed_percent(difference)
      "#{difference.negative? ? "−" : "+"}#{number_to_percentage(difference.abs * 100, precision: 0)}"
    end
  end
end
