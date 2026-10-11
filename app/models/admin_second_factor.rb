# encoding: UTF-8

# In MongoDB rather than the session, since a client can resend an older
# session cookie to undo anything recorded there, and rather than the cache,
# which each process keeps its own of.
class AdminSecondFactor
  include Mongoid::Document

  ID = "admin"
  # Authenticator apps' default, so any app's code fits.
  CODE_LENGTH = 6

  # For a phone clock that is a little off.
  DRIFT = 30.seconds
  # Wrong codes from anywhere, so guessing can't be spread across IPs or
  # sessions. At 10 per 15 minutes, finding one of the few valid codes in a
  # million takes about a year of nonstop tries.
  MAX_FAILURES = 10
  FAILURE_WINDOW = 15.minutes

  field :_id, type: String, overwrite: true
  # So a code seen over someone's shoulder can't be used again.
  field :last_code_at, type: Integer
  # Digests rather than the codes, so this collection doesn't hold them.
  field :used_recovery_codes, type: Array, default: []
  field :failures, type: Integer, default: 0
  field :failures_since, type: Time

  class << self
    # The kind is the page's, so each page takes only the code it asks for.
    def redeem(given, as:)
      return false if locked?

      given = given.to_s.gsub(/\s/, "")
      accepted = case as
      when :code then given.match?(/\A\d{#{CODE_LENGTH}}\z/) && redeem_code(given)
      when :recovery_code then redeem_recovery_code(given)
      else raise ArgumentError, "unknown code kind #{as.inspect}"
      end
      record_failure unless accepted
      accepted
    end

    # Checked before the code, so a right guess during a lockout isn't
    # revealed by being accepted.
    def locked?
      record = find_record
      record.present? &&
        record.failures >= MAX_FAILURES &&
        record.failures_since&.after?(FAILURE_WINDOW.ago)
    end

    def recovery_codes_left
      used = find_record&.used_recovery_codes || []
      AdminCredentials.recovery_codes.count do |code|
        !used.include?(digest(code))
      end
    end

    private

    def redeem_code(given)
      time_step = AdminCredentials.totp.verify(
        given,
        drift_behind: DRIFT.to_i,
        drift_ahead: DRIFT.to_i
      )
      # $not rather than $lt, which would skip a record that has no code yet.
      time_step && claim(
        {last_code_at: {"$not" => {"$gte" => time_step}}},
        {"$set" => {last_code_at: time_step}}
      )
    end

    def redeem_recovery_code(given)
      given = AdminCredentials.normalize_recovery_code(given)
      # Every code compared, constant-time, so timing can't reveal which one
      # came close.
      match = AdminCredentials.recovery_codes.map do |code|
        ActiveSupport::SecurityUtils.secure_compare(given, code)
      end.any?
      return false unless match

      digest = digest(given)
      claim(
        {used_recovery_codes: {"$ne" => digest}},
        {"$push" => {used_recovery_codes: digest}}
      )
    end

    # One atomic update, so two requests racing with the same code can't
    # both be accepted.
    def claim(condition, update)
      collection.update_one({_id: ID}.merge(condition), update, upsert: true)
      true
    rescue Mongo::Error::OperationFailure => e
      raise unless e.code == 11000 # duplicate key: already used

      false
    end

    def record_failure
      counted = collection.update_one(
        {
          _id: ID,
          failures_since: {"$gt" => FAILURE_WINDOW.ago}
        },
        {"$inc" => {failures: 1}}
      )
      return if counted.modified_count.positive?

      collection.update_one(
        {_id: ID},
        {"$set" => {failures: 1, failures_since: Time.current}},
        upsert: true
      )
    end

    def find_record
      where(_id: ID).first
    end

    def digest(code)
      OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "recovery\0#{code}")
    end
  end
end
