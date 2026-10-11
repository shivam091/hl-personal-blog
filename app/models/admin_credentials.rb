# encoding: UTF-8

# There's only one login, so it lives in the encrypted Rails
# credentials rather than a users collection, and an unset login locks
# everyone out.
module AdminCredentials
  # So the authenticator app's entry isn't mistaken for another account's.
  TOTP_ISSUER = "Personal blog admin"
  # Shared by the generator and the recovery code page's boxes, so the two
  # can't drift apart.
  RECOVERY_CODE_GROUPS = [5, 5].freeze

  class << self
    # The second factor is required, not optional, so a deploy that forgot
    # the secret refuses logins rather than falling back to the password alone.
    def configured?
      username.present? && password.present? && totp_secret.present?
    end

    # Constant-time so response timing can't reveal which part was wrong or
    # how much of it matched.
    def valid?(given_username, given_password)
      return false unless configured?

      username_matches = ActiveSupport::SecurityUtils.secure_compare(given_username.to_s, username)
      password_matches = ActiveSupport::SecurityUtils.secure_compare(given_password.to_s, password)
      username_matches & password_matches
    end

    # Lets a credential change sign out existing sessions without ever
    # putting the password or TOTP secret in the session cookie. The secret
    # is in it so replacing a lost phone's secret signs that phone out.
    def fingerprint
      OpenSSL::HMAC.hexdigest(
        "SHA256",
        Rails.application.secret_key_base,
        [username, password, totp_secret].join("\0")
      )
    end

    def username
      login[:username].to_s
    end

    def totp
      ROTP::TOTP.new(totp_secret, issuer: TOTP_ISSUER)
    end

    # Normalized, so a code typed with or without its dash or in capitals
    # still matches.
    def recovery_codes
      Array(login[:recovery_codes]).map { |code| normalize_recovery_code(code) }.compact_blank
    end

    def normalize_recovery_code(code)
      code.to_s.downcase.gsub(/[^a-z0-9]/, "")
    end

    private

    def password
      login[:password].to_s
    end

    def totp_secret
      login[:totp_secret].to_s
    end

    def login
      Rails.application.credentials.admin || {}
    end
  end
end
