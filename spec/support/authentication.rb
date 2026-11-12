# encoding: UTF-8

module AuthenticationHelpers
  ADMIN_USERNAME = "admin"
  ADMIN_PASSWORD = "correct horse battery staple"
  ADMIN_TOTP_SECRET = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP"
  ADMIN_RECOVERY_CODES = ["abcde-fghjk", "mnpqr-stuvw"].freeze

  # Stops after a refused password, so specs can check that response.
  def sign_in(username: ADMIN_USERNAME, password: ADMIN_PASSWORD, code: current_totp_code)
    sign_in_password(username: username, password: password)
    unless response.redirect? &&
      response.location.end_with?(new_session_code_path)
      return
    end

    # Each spec sign-in is a new login, not a replay of the code the last
    # one used within the same 30 seconds.
    AdminSecondFactor.delete_all
    post session_code_path, params: {otp: code}
  end

  def sign_in_password(username: ADMIN_USERNAME, password: ADMIN_PASSWORD)
    post session_path, params: {username: username, password: password}
  end

  def current_totp_code(at: Time.current)
    ROTP::TOTP.new(ADMIN_TOTP_SECRET).at(at)
  end

  # Specs must not depend on whatever login the local credentials file holds.
  def stub_admin_credentials(options = {})
    defaults = {
      username: ADMIN_USERNAME,
      password: ADMIN_PASSWORD,
      totp_secret: ADMIN_TOTP_SECRET,
      recovery_codes: ADMIN_RECOVERY_CODES
    }

    allow(Rails.application.credentials).to receive(:admin) do
      defaults.merge(options)
    end
  end
end

RSpec.configure do |config|
  config.include AuthenticationHelpers
  config.include ActiveSupport::Testing::TimeHelpers

  config.before do
    stub_admin_credentials
    # Off unless a spec turns it on, so a reCAPTCHA key in the local
    # credentials doesn't turn away the token-less test sign-in.
    allow(Rails.application.credentials).to receive(:recaptcha) { nil }
  end

  config.before(type: :request) do |example|
    sign_in unless example.metadata[:signed_out]
  end
end
