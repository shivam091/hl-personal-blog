# encoding: UTF-8

module Yandex
  # In the database rather than the credentials, as Yandex replaces the
  # refresh token at every renewal, which a deployed app couldn't write back.
  class OauthToken
    include Mongoid::Document

    ID = "webmaster"
    # Yandex advises renewing every three months, whatever time is left.
    REFRESH_AFTER = 3.months
    REFRESH_BEFORE_EXPIRY = 1.week

    store_in client: :yandex, collection: "yandex_oauth_tokens"

    field :_id, type: String, default: ID, overwrite: true
    # Encrypted with the environment's own secret, so a dump holds nothing
    # usable and production's token copied to development can't be used there.
    field :encrypted_access_token, type: String
    field :encrypted_refresh_token, type: String
    field :issued_at, type: Time
    field :expires_at, type: Time

    class << self
      # Nil for one this environment can't read, which is as good as none.
      def current
        token = where(_id: ID).first
        token if token&.access_token.present?
      end

      def store(answer)
        now = Time.current
        token = where(_id: ID).first || new
        # Yandex may leave the refresh token out, and the last one still works.
        token.encrypted_refresh_token = encrypt(answer["refresh_token"]) if answer["refresh_token"].present?
        token.update!(
          encrypted_access_token: encrypt(answer["access_token"]),
          issued_at: now,
          expires_at: (now + answer["expires_in"].to_i if answer["expires_in"].to_i.positive?)
        )
        token
      end

      def encrypt(value)
        encryptor.encrypt_and_sign(value)
      end

      def decrypt(value)
        encryptor.decrypt_and_verify(value) if value.present?
      rescue ActiveSupport::MessageEncryptor::InvalidMessage
        nil
      end

      private

      def encryptor
        ActiveSupport::MessageEncryptor.new(
          Rails.application.key_generator.generate_key("yandex oauth token", 32),
          cipher: "aes-256-gcm"
        )
      end
    end

    def access_token
      self.class.decrypt(encrypted_access_token)
    end

    def refresh_token
      self.class.decrypt(encrypted_refresh_token)
    end

    def expired?
      expires_at.present? && expires_at.past?
    end

    def refresh_due?
      issued_at.nil? ||
        issued_at < REFRESH_AFTER.ago ||
        (expires_at.present? && expires_at < REFRESH_BEFORE_EXPIRY.from_now)
    end
  end
end
