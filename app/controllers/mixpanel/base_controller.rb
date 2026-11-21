# encoding: UTF-8

module Mixpanel
  # Every Mixpanel page reads a period from the URL and the same report, so a
  # link between them keeps the selection.
  class BaseController < ApplicationController
    private

    # A page without a layout has no saved period to open on.
    def load_report
      @layout = list_layout
      @period = @layout ? @layout.period(params) : Period.new(params)
      @report = Report.new(@period)
    end
  end
end
