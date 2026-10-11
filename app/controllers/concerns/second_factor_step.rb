# encoding: UTF-8

# So a leaked password alone doesn't sign anyone in. Shared by the
# authenticator and recovery code pages, so neither is an easier way past.
# Reachable only just after the password passed, so the password's rate
# limit still stands in front of both.
module SecondFactorStep
  extend ActiveSupport::Concern

  included do
    allow_unauthenticated_access only: %i[new create]

    before_action :redirect_if_signed_in
    before_action :require_password_passed

    # Per IP and shared by both pages, on top of AdminSecondFactor's limit
    # across all IPs, so one source can't use up the shared allowance alone
    # as quickly, nor double its tries by switching page.
    rate_limit to: 5,
               within: 3.minutes,
               only: :create,
               scope: :second_factor,
               with: -> { redirect_to(
                 {action: :new},
                 alert: "Too many codes tried. Try again in a few minutes."
               ) }
  end

  def new
  end

  def create
    if AdminSecondFactor.locked?
      flash.now[:alert] = "Too many wrong codes. Try again in a few minutes."
      return render :new, status: :unprocessable_content
    end

    unless AdminSecondFactor.redeem(given_code, as: code_kind)
      flash.now[:alert] = "That code isn't right, or has already been used."
      return render :new, status: :unprocessable_content
    end

    redirect_to start_authenticated_session || root_path,
                notice: signed_in_notice
  end

  private

  # One box per character, so the code arrives in pieces; a plain string
  # still works for a client that sends it whole.
  def given_code
    Array.wrap(params[:otp]).grep(String).join
  end

  def signed_in_notice
  end

  def redirect_if_signed_in
    redirect_to root_path if authenticated?
  end

  def require_password_passed
    return if password_passed?

    forget_password_passed
    redirect_to new_session_path, alert: "Sign in again to enter a code."
  end
end
