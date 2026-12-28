# encoding: UTF-8

module Brave
  class VisitsController < ApplicationController
    def show
      @period = Period.new(params)
      @granularity = ChartGranularity.new(params, period: @period)
      @visits = Visits.new(@period)

      respond_to do |format|
        format.html
        format.csv do
          send_csv @visits.to_csv, filename: "brave-visits-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
            detail: "Visits from Brave, #{@period}"
        end
      end
    end
  end
end
