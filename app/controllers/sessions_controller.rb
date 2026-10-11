# encoding: UTF-8

# The only way into the admin, so it's reachable signed out and rate limited
# against password guessing. A right password doesn't sign in on its own, so
# a leaked one isn't enough.
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  rate_limit to: 10,
             within: 3.minutes,
             only: :create,
             with: -> { redirect_to new_session_path,
                                    alert: "Too many login attempts. Try again in a few minutes." }

  def new
    redirect_to root_path if authenticated?
  end

  def create
    password_correct = AdminCredentials.valid?(params[:username], params[:password])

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
