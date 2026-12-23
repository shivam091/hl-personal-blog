# encoding: UTF-8

module Reports
  module HealthHelper
    REQUEST_STATUS_COLORS = {
      "2xx" => ChartsHelper::SHARE_COLORS[2],
      "3xx" => ChartsHelper::SHARE_COLORS[0],
      "4xx" => ChartsHelper::SHARE_COLORS[3],
      "5xx" => ChartsHelper::SHARE_COLORS[1]
    }.freeze
    # Good outcomes in cool hues and bad in warm ones, so a run of failures
    # shows as colour as well as height.
    SYNC_OUTCOMES = {
      "succeeded" => ["Succeeded", ChartsHelper::SHARE_COLORS[2]],
      "partial" => ["With errors", ChartsHelper::SHARE_COLORS[3]],
      "failed" => ["Failed", ChartsHelper::SHARE_COLORS[1]],
      "stalled" => ["Stalled", ChartsHelper::SHARE_OTHER_COLOR],
      "in_progress" => ["In progress", ChartsHelper::SHARE_COLORS[0]]
    }.freeze

    def request_status_series(requests, granularity)
      requests.daily_by_status.map do |status, values|
        ChartsHelper::Series.new(
          name: status,
          values: granularity.sums(requests.dates, values),
          color: REQUEST_STATUS_COLORS[status]
        )
      end
    end

    def sync_outcome_series(daily_by_outcome)
      daily_by_outcome.map do |outcome, values|
        name, color = SYNC_OUTCOMES.fetch(outcome)
        ChartsHelper::Series.new(name: name, values: values, color: color)
      end
    end

    # Beside a count, so a tile reads the same in a quiet period as in a busy one.
    def count_share(part, total)
      number_to_percentage(part * 100.0 / total, precision: 1)
    end

    # The change is stacked under the figure, so a column's figures stay aligned.
    def change_cell(figure, change = nil, extra: nil)
      tag.td(safe_join([figure, change].compact, "\n"), class: [cell_class, extra])
    end

    # Each line's earlier period dotted beside it in the same colour, the one
    # the chart would give it when it has none, so the two read as a pair.
    def with_earlier_lines(lines, earlier, size, previous_name)
      return lines unless earlier

      lines + lines.each_with_index.map do |line, index|
        ChartsHelper::Series.new(
          name: "#{line.name}, #{previous_name}",
          values: aligned(earlier[index], size),
          dotted: true,
          color: line.color || ChartsHelper::LINE_COLORS[index],
          against: line
        )
      end
    end
  end
end
