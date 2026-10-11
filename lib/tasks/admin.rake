# encoding: UTF-8

namespace :admin do
  # So a code copied out by hand can't be misread.
  recovery_code_alphabet = "abcdefghjkmnpqrstuvwxyz23456789".chars
  generate_recovery_codes = lambda do
    Array.new(10) do
      AdminCredentials::RECOVERY_CODE_GROUPS.map do |size|
        Array.new(size) { recovery_code_alphabet.sample(random: SecureRandom) }.join
      end.join("-")
    end
  end
  recovery_codes_yaml = ->(codes) {
    (["recovery_codes:"] + codes.map { |code| "  - #{code}" }).join("\n")
  }

  desc "Generate a TOTP secret and recovery codes to paste into the credentials' admin section"
  task totp_setup: :environment do
    secret = ROTP::Base32.random
    uri = ROTP::TOTP.new(
      secret,
      issuer: AdminCredentials::TOTP_ISSUER
    ).provisioning_uri("admin")

    puts <<~TEXT
      Add to the authenticator app, by entering the secret or opening this URI
      (or a QR code of it):

        #{uri}

      Then add to the admin section of the credentials, with
      bin/rails credentials:edit [--environment production]:

        totp_secret: #{secret}
      #{recovery_codes_yaml.call(generate_recovery_codes.call).indent(2)}

      Keep the recovery codes somewhere other than the phone; each signs in once.
      Changing totp_secret signs out every session.
    TEXT
  end

  # Separate from totp_setup, so running out of codes doesn't mean setting up
  # the authenticator app again.
  desc "Generate new recovery codes, keeping the TOTP secret, to replace those in the credentials' admin section"
  task recovery_codes: :environment do
    puts <<~TEXT
      Replace recovery_codes in the admin section of the credentials, with
      bin/rails credentials:edit [--environment production], leaving
      totp_secret as it is:

    TEXT
    puts recovery_codes_yaml.call(generate_recovery_codes.call).indent(2)
    puts <<~TEXT

      The old codes stop working as soon as the credentials are deployed. Keep
      the new ones somewhere other than the phone; each signs in once.
    TEXT
  end
end
