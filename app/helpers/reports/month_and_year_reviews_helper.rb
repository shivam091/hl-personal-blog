# encoding: UTF-8

module Reports
  module MonthAndYearReviewsHelper
    MOVER_KEYS = [
      ["Before", ChartsHelper::SHARE_OTHER_COLOR, :circle],
      ["Now", ChartsHelper::SHARE_COLORS[0], :square]
    ].freeze

    def review_dates(period)
      dates = "#{l(period.from)} – #{l(period.to)}"
      return dates unless period.compare?

      against = if period.year_on_year?
        "the same days a year earlier"
      else
        period.previous
      end
      "#{dates}, against #{against}"
    end

    def review_count(count, before)
      safe_join(
        [
          number_with_delimiter(count),
          (row_change(count, before, DashboardHelper::HIGHER_IS_BETTER) if before)
        ].compact,
        "\n"
      )
    end

    # One scale for the risers and the fallers, so the two cards can be read
    # against each other.
    def review_movers_scale(movers)
      axis_scale(movers.flatten(1).flat_map do |_, now, before, _|
        [now, before]
      end.max.to_f)
    end

    def review_movers_chart(rows, review:, title:, scale:)
      step, top = scale
      named = rows.map do |path, now, before, _|
        [review.names[path] || path, [before, now], path]
      end
      links = named.to_h do |name, _, path|
        [name, page_view_path(path, **review.period.query)]
      end

      dumbbell_chart(
        named.map { |name, values, _| [name, values] },
        keys: MOVER_KEYS,
        top: top,
        ticks: (0..(top / step).round).map { |index| (index * step).round },
        links: links,
        x_title: "Views",
        y_title: "Page",
        label: "#{title} pages, views before and now"
      )
    end
  end
end
