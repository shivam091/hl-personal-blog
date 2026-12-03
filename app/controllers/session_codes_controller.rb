# encoding: UTF-8

# So a leaked password alone doesn't sign anyone in. Reachable only just after
# the password passed, so the password's rate limit still stands in front of it.
class SessionCodesController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  before_action :redirect_if_signed_in
  before_action :require_password_passed

  # Per IP, on top of AdminSecondFactor's limit across all of them, so one
  # source can't use up the shared allowance alone as quickly.
  rate_limit to: 5,
             within: 3.minutes,
             only: :create,
             with: -> { redirect_to new_session_code_path, alert: "Too many codes tried. Try again in a few minutes." }

  def new
  end

  def create
    if AdminSecondFactor.locked?
      flash.now[:alert] = "Too many wrong codes. Try again in a few minutes."
      return render :new, status: :unprocessable_content
    end

    kind = AdminSecondFactor.redeem(params[:otp])
    unless kind
      flash.now[:alert] = "That code isn't right, or has already been used."
      return render :new, status: :unprocessable_content
    end

    redirect_to start_authenticated_session || root_path, notice: recovery_notice(kind)
  end

  private

  def redirect_if_signed_in
    redirect_to root_path if authenticated?
  end

  def require_password_passed
    return if password_passed?

    forget_password_passed
    redirect_to new_session_path, alert: "Sign in again to enter a code."
  end

  # So the admin knows to make new codes before running out.
  def recovery_notice(kind)
    return unless kind == :recovery_code

    "Signed in with a recovery code. #{helpers.pluralize(AdminSecondFactor.recovery_codes_left, "recovery code")} left."
  end
end
