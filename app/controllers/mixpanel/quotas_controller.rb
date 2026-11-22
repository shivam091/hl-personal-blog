# encoding: UTF-8

module Mixpanel
  class QuotasController < ApplicationController
    def show
      @quota = Quota.new
    end
  end
end
