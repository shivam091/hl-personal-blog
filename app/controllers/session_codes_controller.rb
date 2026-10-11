# encoding: UTF-8

class SessionCodesController < ApplicationController
  include SecondFactorStep

  private

  def code_kind
    :code
  end
end
