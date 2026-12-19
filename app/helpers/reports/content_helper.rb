# encoding: UTF-8

module Reports
  module ContentHelper
    # Picked through the same script as a chart's granularity, so the page
    # reloads with the choice kept in the URL.
    def chart_param_picker(param, label, choices, selected, **options)
      id = param.to_s.dasherize
      safe_join(
        [
          label_tag(id, label, class: "sr-only"),
          picker_select_tag(
            param,
            options_for_select(choices, selected),
            **options,
            id: id,
            class: select_class,
            data: {
              controller: "chart-granularity",
              chart_granularity_param_value: param.to_s,
              action: "chart-granularity#change"
            }
          )
        ],
        "\n"
      )
    end

    def feed_type_choices
      FeedEntry::TYPES.map { |type| [type.pluralize.capitalize, type] }
    end

    def engine_search_heads(content)
      ["Google", *content.engines.map { |engine| engine.class::NAME }].flat_map do |name|
        [report_th("#{name} clicks"), report_th("#{name} impressions")]
      end
    end

    def views_per_entry_chart(rows, key, earlier, y_title:, label:, previous_name:)
      ranking_chart(
        rows.sort_by { |row| [-row[:average_views], row[key]] }.map do |row|
          [row[key], row[:average_views].round, "bg-slate-600", ChartsHelper::BAR_COLOR]
        end,
        total: nil,
        x_title: "Views per entry",
        y_title: y_title,
        label: label,
        previous: earlier&.transform_values { |row| row[:average_views].round },
        previous_name: previous_name
      )
    end

    def content_rhythm_tiles(rhythm)
      gap = rhythm.longest_gap
      streak = rhythm.longest_streak
      [
        ["Since the last entry", "Days from the latest publishing day to today, with that day's date below.",
         pluralize(rhythm.since_last, "day"), l(rhythm.last_published)],
        ["Typical gap", "The median wait from one publishing day to the next: half the gaps are shorter and half longer, so one long break doesn't skew it.",
         rhythm.median_gap ? pluralize(rhythm.median_gap, "day") : "—", "The median wait"],
        ["Longest gap", "The longest wait between two publishing days, and the days it ran between.",
         gap ? pluralize(gap.days, "day") : "—", ("#{l(gap.from)} – #{l(gap.to)}" if gap)],
        ["Longest streak", "The most weeks in a row, Monday to Sunday, with at least one entry published in each.",
         pluralize(streak.weeks, "week"), "From the week of #{l(streak.from)}"],
        ["Current streak", "Weeks in a row up to now with at least one entry. This week doesn't break it before it's over, so it drops to 0 only once a whole week passes with nothing published.",
         pluralize(rhythm.current_streak, "week"), "With an entry every week"]
      ]
    end
  end
end
