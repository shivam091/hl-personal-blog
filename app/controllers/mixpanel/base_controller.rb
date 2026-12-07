# encoding: UTF-8

module Mixpanel
  # Every Mixpanel page reads a period from the URL and the same report, so a
  # link between them keeps the selection.
  class BaseController < ApplicationController
    private

    def load_report
      @period = Period.new(params)
      @report = Report.new(@period)
      @granularity = ChartGranularity.new(params, period: @period)
    end
  end
end
