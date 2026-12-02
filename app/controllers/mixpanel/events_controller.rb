# encoding: UTF-8

module Mixpanel
  class EventsController < BaseController
    before_action :load_report

    # Enough of the latest to see what an event looks like without paging.
    LATEST = 50

    def index; end

    def show
      @name = params[:name]
      @latest = Event.human.where(name: @name, date: @period.from..@period.to).order(time: :desc).limit(LATEST).to_a
    end
  end
end
