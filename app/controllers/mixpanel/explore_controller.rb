# encoding: UTF-8

module Mixpanel
  # A page of its own rather than more cards on the others, since a breakdown's charts need the width and a table
  # to tick rows in.
  class ExploreController < BaseController
    before_action :load_report
    before_action :load_explore

    def index
      return send_export if request.format.csv?

      @pagination = Pagination.new(LoadedRows.new(@rows), params)
    end

    private

    # So an unknown breakdown is a 404 rather than a 500.
    def load_explore
      @breakdown = Explore::BREAKDOWNS[params[:breakdown]]
      raise ActionController::RoutingError, "No #{params[:breakdown]} breakdown" unless @breakdown

      @explore = Explore.new(@report, @breakdown)
      columns = @explore.metrics.to_h { |metric| [metric.field.to_s, "desc"] }.merge(@breakdown.keys.to_h do |key|
        [key.to_s, "asc"]
      end)
      @sorting = Sorting.new(params, columns: columns)
      @rows = @sorting.sort_rows(@explore.rows, tiebreak: ->(row) {
        row.values.map(&:to_s)
      }) { |row, column| row.value(column) }
      @plotting = BreakdownChart::Plotting.read(params, width: @breakdown.keys.size, period: @period, since: ChartGranularity::NEW_SOURCES_SINCE)
      @chart = @explore.chart(@plotting) if @rows.any?
    end

    def send_export
      send_csv @explore.to_csv,
               filename: "mixpanel-explore-#{@breakdown.key}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
               detail: "Mixpanel explore: #{@breakdown.label.downcase}, #{@period}"
    end
  end
end
