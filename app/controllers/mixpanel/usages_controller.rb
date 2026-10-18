# encoding: UTF-8

module Mixpanel
  class UsagesController < ApplicationController
    def show
      @usage = Usage.new(month: Usage.parse_month(params[:month]))
      @quota = Quota.new
    end
  end
end
