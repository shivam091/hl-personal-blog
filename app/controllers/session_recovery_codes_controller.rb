# encoding: UTF-8

# For when the phone with the authenticator app is lost.
class SessionRecoveryCodesController < ApplicationController
  include SecondFactorStep

  private

  def code_kind
    :recovery_code
  end

  # So new codes get made before the last one is used up.
  def signed_in_notice
    "Signed in with a recovery code. #{helpers.pluralize(AdminSecondFactor.recovery_codes_left, "recovery code")} left."
  end
end
