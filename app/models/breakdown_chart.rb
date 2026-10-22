# encoding: UTF-8

# Apart from how the figures are grouped, in the database or in memory, so one pair of charts serves every report.
BreakdownChart = Struct.new(
  :metric,
  :dates,
  :total,
  :rows,
  :plotting,
  :previous_total,
  :previous_name,
  keyword_init: true
) do
  def plotted?(values)
    rows.any? { |row| row.values == values }
  end
end

class BreakdownChart
  # As many as the categorical palette has hues, so no two lines share one.
  ROWS = ChartsHelper::SHARE_COLORS.size

  Row = Struct.new(
    :values,
    :label,
    :value,
    :daily,
    :previous_value,
    :previous_daily,
    keyword_init: true
  )

  # Kept in the URL, so sorting, paging or another period doesn't lose
  # what's charted. Nothing ticked charts the leading rows, so a report
  # opens with a chart.
  Plotting = Struct.new(:rows, :total, :by, :opening, keyword_init: true) do
    class << self
      def read(params, width:, period: nil, since: nil)
        rows = begin
          JSON.parse(params[:plot].to_s) if params[:plot].present?
        rescue JSON::ParserError
          # A hand-edited URL falls back to the default chart rather than erroring.
          nil
        end
        rows = nil unless rows.is_a?(Array) && rows.all? do |row|
          row.is_a?(Array) && row.size == width && row.all? do |value|
            value.nil? || value.is_a?(String)
          end
        end
        new(
          rows: rows&.uniq&.first(BreakdownChart::ROWS),
          total: params[:plot_total] != "0",
          by: ChartGranularity.clamp(params[:plot_by], period, since: since),
          opening: ChartGranularity.opening(period, since: since)
        )
      end
    end

    def query
      {
        plot: (rows.to_json if rows),
        plot_total: ("0" unless total),
        plot_by: (by unless by == opening)
      }.compact
    end
  end
end
