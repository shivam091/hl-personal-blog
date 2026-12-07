# encoding: UTF-8

module DataQualityReportsHelper
  COVERAGE_SHADES = {present: "bg-slate-600", missing: "bg-amber-200", before: "bg-slate-100", quiet: "bg-slate-300"}.freeze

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
    [DayCoverage.new("Blog views", blog_daily.each_with_index.filter_map { |count, index| (within.from + index) if count.positive? }),
     DayCoverage.new("Search Console", search.days_with_data(within)),
     DayCoverage.new("reCAPTCHA", Google::Recaptcha::Stat.where(date: within.from..within.to).distinct(:date).map(&:to_date)),
     *DayCoverage.tallies(within)]
  end

  # Mixpanel's count against the blog's, signed so a shortfall reads apart from a surplus.
  def signed_percent(difference)
    "#{difference.negative? ? "−" : "+"}#{number_to_percentage(difference.abs * 100, precision: 0)}"
  end
end
