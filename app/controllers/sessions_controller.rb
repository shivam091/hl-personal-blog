# encoding: UTF-8

# The only way into the admin, so it's reachable signed out and rate limited
# against password guessing. A right password doesn't sign in on its own, so
# a leaked one isn't enough.
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  # One name for the token's action, since the verifier refuses a token
  # requested for any other.
  RECAPTCHA_ACTION = "login"

  rate_limit to: 10,
             within: 3.minutes,
             only: :create,
             with: -> { redirect_to new_session_path,
                                    alert: "Too many login attempts. Try again in a few minutes." }

  def new
    redirect_to root_path if authenticated?
  end

  # reCAPTCHA first, so a bot learns nothing about the password.
  def create
    verdict = Google::Recaptcha::Verifier.check(
      params[:recaptcha_token],
      action: RECAPTCHA_ACTION,
      remote_ip: request.remote_ip,
      user_agent: request.user_agent
    )
    unless verdict.human?
      flash.now[:alert] = "Couldn't confirm you're not a bot. Please try again."
      return render :new, status: :unprocessable_content
    end

    password_correct = AdminCredentials.valid?(params[:username], params[:password])
    # Google tunes this site's scores on feedback, and a password guess is the
    # clearest sign it gets of who was a bot. In the background, so the login
    # doesn't wait on it.
    if verdict.assessment_name
      Google::Recaptcha::AnnotateAssessmentJob.perform_later(
        verdict.assessment_name,
        password_correct ? "CORRECT_PASSWORD" : "INCORRECT_PASSWORD"
      )
    end

    if password_correct
      record_password_passed
      redirect_to new_session_code_path
    else
      flash.now[:alert] = if AdminCredentials.configured?
        "Incorrect username or password."
      else
        "Login isn't set up: set admin.username, admin.password and admin.totp_secret in the credentials."
      end
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    end_authenticated_session
    redirect_to new_session_path, notice: "Signed out."
  end
end
