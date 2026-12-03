# encoding: UTF-8

namespace :admin do
  desc "Generate a TOTP secret and recovery codes to paste into the credentials' admin section"
  task totp_setup: :environment do
    secret = ROTP::Base32.random
    uri = ROTP::TOTP.new(secret, issuer: AdminCredentials::TOTP_ISSUER).provisioning_uri("admin")
    # So a code copied out by hand can't be misread.
    alphabet = "abcdefghjkmnpqrstuvwxyz23456789".chars
    recovery_codes = Array.new(10) { Array.new(2) { Array.new(5) { alphabet.sample(random: SecureRandom) }.join }.join("-") }

    puts <<~TEXT
      Add to the authenticator app, by entering the secret or opening this URI
      (or a QR code of it):

        #{uri}

      Then add to the admin section of the credentials, with
      bin/rails credentials:edit [--environment production]:

        totp_secret: #{secret}
        recovery_codes:
      #{recovery_codes.map { |code| "    - #{code}" }.join("\n")}

      Keep the recovery codes somewhere other than the phone; each signs in once.
      Changing totp_secret signs out every session.
    TEXT
  end
end
